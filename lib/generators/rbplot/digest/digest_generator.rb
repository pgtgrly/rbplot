# frozen_string_literal: true

require "rails/generators"

module Rbplot
  module Generators
    # rails generate rbplot:digest weekly_kpis [--every week] [--to ops@example.com]
    #
    # A scheduled KPI email: a job that builds the charts and a PDF report, a mailer that
    # embeds the charts (with dark-mode variants) and attaches the PDF, and the email view.
    # Schedule it with your queue (Solid Queue recurring tasks, sidekiq-cron, cron).
    class DigestGenerator < ::Rails::Generators::NamedBase
      source_root File.expand_path("templates", __dir__)

      class_option :every, type: :string, default: "week", desc: "day, week or month"
      class_option :to, type: :string, default: "team@example.com", desc: "Recipient address"

      def create_job
        template "job.rb.tt", "app/jobs/#{file_name}_digest_job.rb"
      end

      def create_mailer
        template "mailer.rb.tt", "app/mailers/#{file_name}_digest_mailer.rb"
        template "digest.html.erb.tt", "app/views/#{file_name}_digest_mailer/digest.html.erb"
      end

      def show_schedule
        schedule = { "day" => "every day at 7am", "week" => "every monday at 7am", "month" => "on the first day of every month at 7am" }
        say <<~MSG

          Schedule it, for example in config/recurring.yml (Solid Queue):

            #{file_name}_digest:
              class: #{class_name}DigestJob
              schedule: #{schedule.fetch(options[:every], 'every monday at 7am')}

          Try it now:  #{class_name}DigestJob.perform_now
        MSG
      end

      private

      def period
        { "day" => "1.day", "week" => "1.week", "month" => "1.month" }.fetch(options[:every], "1.week")
      end
    end
  end
end
