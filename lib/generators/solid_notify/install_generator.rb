# frozen_string_literal: true

require "rails/generators"
require "rails/generators/migration"

module SolidNotify
  module Generators
    class InstallGenerator < Rails::Generators::Base
      include Rails::Generators::Migration
      
      source_root File.expand_path("templates", __dir__)

      def self.next_migration_number(path)
        if @prev_migration_nr
          @prev_migration_nr += 1
        else
          @prev_migration_nr = Time.now.utc.strftime("%Y%m%d%H%M%S").to_i
        end
        @prev_migration_nr.to_s
      end

      def create_migration_file
        migration_template(
          "create_solid_notifications.rb",
          "db/migrate/create_solid_notifications.rb",
          migration_version: migration_version
        )
      end

      def create_initializer
        template "solid_notify.rb", "config/initializers/solid_notify.rb"
      end

      def add_routes
        route "mount SolidNotify::Engine => '/solid_notify'"
      end

      def display_readme
        readme "README" if behavior == :invoke
      end

      private

      def rails_version_number
        Rails::VERSION::STRING.to_f
      end

      def migration_version
        "[#{rails_version_number}]"
      end
    end
  end
end