# frozen_string_literal: true

module SolidNotify
  class TemplatePreview
    attr_reader :channel, :template_name, :resolver
    
    def initialize(channel, template_name, resolver: nil)
      @channel = channel.to_s
      @template_name = template_name
      @resolver = resolver || TemplateResolver.new
    end
    
    def render(data = {}, format: nil)
      sample_data = default_sample_data.merge(data)
      format ||= default_format_for_channel
      
      result = resolver.resolve(channel, template_name, sample_data, format: format)
      
      if result.nil?
        raise TemplateError, "Template not found: #{channel}/#{template_name}"
      end
      
      wrap_preview(result, format)
    end
    
    def render_all_formats
      formats = available_formats
      results = {}
      
      formats.each do |format|
        begin
          results[format] = render({}, format: format)
        rescue TemplateError
          # Skip formats that don't exist
        end
      end
      
      results
    end
    
    def sample_data
      default_sample_data
    end
    
    def exists?
      resolver.template_exists?(channel, template_name)
    end
    
    private
    
    def default_format_for_channel
      case channel
      when "email"
        "html"
      when "telegram"
        "markdown"
      else
        "text"
      end
    end
    
    def available_formats
      case channel
      when "email"
        %w[html text]
      when "telegram"
        %w[markdown html text]
      else
        %w[text]
      end
    end
    
    def default_sample_data
      {
        name: "John Doe",
        recipient: sample_recipient,
        message: "This is a sample notification message for preview purposes.",
        title: template_name.humanize,
        subject: "#{template_name.humanize} - Preview",
        action_url: "https://example.com/action",
        action_text: "Take Action",
        sender_name: "Your Company",
        unsubscribe_url: "https://example.com/unsubscribe",
        code: "123456",
        date: Date.current.to_s,
        time: Time.current.strftime("%H:%M"),
        amount: 99.99,
        order_id: "ORD-12345",
        emoji: "📧",
        footer: "This is a preview message",
        details: "Additional details about the notification",
        link: "https://example.com",
        contact: "+1-555-123-4567"
      }
    end
    
    def sample_recipient
      case channel
      when "email"
        "user@example.com"
      when "sms", "whatsapp"
        "+15551234567"
      when "telegram"
        "@username"
      else
        "recipient"
      end
    end
    
    def wrap_preview(content, format)
      return content if channel != "email" || format != "html"
      
      # Add preview banner for HTML emails
      preview_banner = <<~HTML
        <div style="background: #fff3cd; color: #856404; padding: 12px; margin-bottom: 20px; border: 1px solid #ffeeba; border-radius: 4px; font-family: sans-serif;">
          <strong>⚠️ Template Preview Mode</strong><br>
          This is a preview of the <code>#{channel}/#{template_name}</code> template with sample data.
        </div>
      HTML
      
      if content.include?("<body")
        content.sub(/<body[^>]*>/, "\\0\n#{preview_banner}")
      else
        preview_banner + content
      end
    end
  end
  
  class TemplatePreviewServer
    def self.start(port: 3030)
      require "webrick"
      require "json"
      
      server = WEBrick::HTTPServer.new(Port: port)
      
      server.mount_proc "/" do |req, res|
        if req.path == "/"
          serve_index(req, res)
        elsif req.path.start_with?("/preview/")
          serve_preview(req, res)
        elsif req.path == "/api/templates"
          serve_template_list(req, res)
        else
          res.status = 404
          res.body = "Not Found"
        end
      end
      
      trap("INT") { server.shutdown }
      
      puts "Template Preview Server running at http://localhost:#{port}"
      puts "Press Ctrl+C to stop"
      
      server.start
    end
    
    private
    
    def self.serve_index(req, res)
      res.content_type = "text/html"
      res.body = <<~HTML
        <!DOCTYPE html>
        <html>
        <head>
          <title>SolidNotify Template Preview</title>
          <style>
            body { font-family: sans-serif; max-width: 1200px; margin: 0 auto; padding: 20px; }
            .templates { display: grid; grid-template-columns: repeat(auto-fill, minmax(300px, 1fr)); gap: 20px; }
            .template-card { border: 1px solid #ddd; padding: 15px; border-radius: 8px; }
            .template-card h3 { margin-top: 0; }
            .preview-link { display: inline-block; margin: 5px 0; }
            iframe { width: 100%; height: 600px; border: 1px solid #ddd; }
          </style>
        </head>
        <body>
          <h1>SolidNotify Template Preview</h1>
          <div id="templates" class="templates">Loading...</div>
          
          <h2>Preview</h2>
          <iframe id="preview" src="about:blank"></iframe>
          
          <script>
            fetch('/api/templates')
              .then(res => res.json())
              .then(templates => {
                const container = document.getElementById('templates');
                container.innerHTML = templates.map(t => `
                  <div class="template-card">
                    <h3>${t.channel}/${t.name}</h3>
                    ${t.formats.map(f => `
                      <a href="/preview/${t.channel}/${t.name}?format=${f}" 
                         target="preview"
                         class="preview-link"
                         onclick="document.getElementById('preview').src=this.href; return false;">
                        Preview (${f})
                      </a>
                    `).join('<br>')}
                  </div>
                `).join('');
              });
          </script>
        </body>
        </html>
      HTML
    end
    
    def self.serve_preview(req, res)
      path_parts = req.path.split("/")
      channel = path_parts[2]
      template_name = path_parts[3]
      format = req.query["format"] || "html"
      
      begin
        preview = TemplatePreview.new(channel, template_name)
        content = preview.render({}, format: format)
        
        res.content_type = format == "html" ? "text/html" : "text/plain"
        res.body = content
      rescue => e
        res.status = 500
        res.body = "Error: #{e.message}"
      end
    end
    
    def self.serve_template_list(req, res)
      templates = []
      
      %w[email sms telegram whatsapp].each do |channel|
        Dir.glob(Rails.root.join("app/views/solid_notify", channel, "*.erb")).each do |path|
          name = File.basename(path).sub(/\.(.*?)\.erb$/, "")
          next if name.start_with?("_") # Skip partials
          
          formats = []
          formats << "html" if path.include?(".html.")
          formats << "text" if path.include?(".text.")
          formats << "markdown" if path.include?(".md.")
          formats << "text" if formats.empty?
          
          templates << {
            channel: channel,
            name: name,
            formats: formats.uniq
          }
        end
      end
      
      res.content_type = "application/json"
      res.body = templates.to_json
    end
  end
end