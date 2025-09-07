# frozen_string_literal: true

require "rails_helper"
require "tmpdir"

RSpec.describe SolidNotify::TemplateResolver do
  let(:resolver) { described_class.new }
  let(:temp_dir) { Dir.mktmpdir }
  
  before do
    allow(Rails).to receive(:root).and_return(Pathname.new(temp_dir))
    allow(SolidNotify.configuration).to receive(:template_paths)
      .and_return(["app/views/solid_notify"])
    
    # Create template directories
    FileUtils.mkdir_p(File.join(temp_dir, "app/views/solid_notify/email"))
    FileUtils.mkdir_p(File.join(temp_dir, "app/views/solid_notify/sms"))
  end
  
  after do
    FileUtils.rm_rf(temp_dir)
  end
  
  describe "#resolve" do
    context "with existing template" do
      before do
        File.write(
          File.join(temp_dir, "app/views/solid_notify/email/welcome.html.erb"),
          "<h1>Welcome <%= @name %>!</h1>"
        )
      end
      
      it "resolves and renders the template" do
        result = resolver.resolve("email", "welcome", { name: "John" })
        expect(result).to include("<h1>Welcome John!</h1>")
      end
      
      it "wraps HTML email in document structure" do
        result = resolver.resolve("email", "welcome", { name: "John" })
        expect(result).to include("<!DOCTYPE html>")
        expect(result).to include("<html>")
        expect(result).to include("<body>")
      end
      
      it "adds Content Security Policy" do
        result = resolver.resolve("email", "welcome", { name: "John" })
        expect(result).to include("Content-Security-Policy")
      end
    end
    
    context "with missing template" do
      it "returns nil" do
        result = resolver.resolve("email", "nonexistent", {})
        expect(result).to be_nil
      end
    end
    
    context "with template error" do
      before do
        File.write(
          File.join(temp_dir, "app/views/solid_notify/email/broken.erb"),
          "<%= undefined_variable %>"
        )
      end
      
      it "handles the error gracefully in production" do
        allow(Rails.env).to receive(:production?).and_return(true)
        result = resolver.resolve("email", "broken", {})
        expect(result).to be_nil
      end
      
      it "raises error in development" do
        allow(SolidNotify::RailsCompat).to receive(:development?).and_return(true)
        expect {
          resolver.resolve("email", "broken", {})
        }.to raise_error(SolidNotify::TemplateError)
      end
    end
    
    context "with different formats" do
      before do
        File.write(
          File.join(temp_dir, "app/views/solid_notify/email/notification.html.erb"),
          "<p>HTML: <%= @message %></p>"
        )
        File.write(
          File.join(temp_dir, "app/views/solid_notify/email/notification.text.erb"),
          "Text: <%= @message %>"
        )
      end
      
      it "selects HTML format" do
        result = resolver.resolve("email", "notification", { message: "Test" }, format: "html")
        expect(result).to include("<p>HTML: Test</p>")
      end
      
      it "selects text format" do
        result = resolver.resolve("email", "notification", { message: "Test" }, format: "text")
        expect(result).to eq("Text: Test")
        expect(result).not_to include("<p>")
      end
    end
    
    context "with localized templates" do
      before do
        FileUtils.mkdir_p(File.join(temp_dir, "app/views/solid_notify/email/es"))
        
        File.write(
          File.join(temp_dir, "app/views/solid_notify/email/greeting.erb"),
          "Hello <%= @name %>"
        )
        File.write(
          File.join(temp_dir, "app/views/solid_notify/email/es/greeting.erb"),
          "Hola <%= @name %>"
        )
      end
      
      it "uses localized template when available" do
        I18n.available_locales = [:en, :es]
        I18n.with_locale(:es) do
          result = resolver.resolve("email", "greeting", { name: "Juan" })
          expect(result).to eq("Hola Juan")
        end
      end
      
      it "falls back to default locale" do
        I18n.with_locale(:en) do
          result = resolver.resolve("email", "greeting", { name: "John" })
          expect(result).to eq("Hello John")
        end
      end
    end
  end
  
  describe "#template_exists?" do
    before do
      File.write(
        File.join(temp_dir, "app/views/solid_notify/sms/alert.erb"),
        "Alert!"
      )
    end
    
    it "returns true for existing template" do
      expect(resolver.template_exists?("sms", "alert")).to be true
    end
    
    it "returns false for non-existing template" do
      expect(resolver.template_exists?("sms", "nonexistent")).to be false
    end
  end
  
  describe "#precompile_templates" do
    before do
      File.write(
        File.join(temp_dir, "app/views/solid_notify/email/test1.erb"),
        "Test 1"
      )
      File.write(
        File.join(temp_dir, "app/views/solid_notify/sms/test2.erb"),
        "Test 2"
      )
    end
    
    it "precompiles all templates" do
      count = resolver.precompile_templates
      expect(count).to eq(2)
    end
    
    it "caches compiled templates" do
      resolver.precompile_templates
      
      # Should use cached version
      expect(File).not_to receive(:read)
      resolver.resolve("email", "test1", {})
    end
  end
  
  describe "#clear_cache!" do
    it "clears the template cache" do
      File.write(
        File.join(temp_dir, "app/views/solid_notify/email/cached.erb"),
        "Cached content"
      )
      
      # Prime the cache
      resolver.resolve("email", "cached", {})
      
      # Clear cache
      resolver.clear_cache!
      
      # Should read from disk again
      expect(File).to receive(:read).and_call_original
      resolver.resolve("email", "cached", {})
    end
  end
  
  describe "security features" do
    context "XSS prevention" do
      before do
        File.write(
          File.join(temp_dir, "app/views/solid_notify/email/xss.html.erb"),
          "<p><%= @user_input %></p>"
        )
      end
      
      it "escapes user input" do
        result = resolver.resolve("email", "xss", { 
          user_input: "<script>alert('XSS')</script>" 
        })
        expect(result).not_to include("<script>alert")
        expect(result).to include("&lt;script&gt;")
      end
    end
    
    context "script tag sanitization" do
      before do
        File.write(
          File.join(temp_dir, "app/views/solid_notify/email/script.html.erb"),
          "<script>malicious();</script><p>Content</p>"
        )
      end
      
      it "removes script tags from HTML emails" do
        result = resolver.resolve("email", "script", {})
        expect(result).not_to include("<script>")
        expect(result).to include("<p>Content</p>")
      end
    end
  end
end