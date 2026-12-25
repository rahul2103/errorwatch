module Errorwatch
  class IssuesController < ApplicationController
    SEARCH_FIELD = "exception_class_or_environment_or_fingerprint_or_occurrences_message_or_occurrences_request_path_cont".freeze

    def index
      @issues = paginated(filtered_issues)
    end

    def show
      @issue = Issue.find(params[:id])
      occurrences = @issue.occurrences
      @occurrence = if params[:occurrence_id].present?
                      occurrences.find(params[:occurrence_id])
                    else
                      occurrences.order(occurred_at: :desc, id: :desc).first
                    end

      return unless @occurrence

      context = @occurrence.parsed_context
      @client_info = context && context["errorwatch_client"]
      @client_info = {} unless @client_info.is_a?(Hash)
      additional_context = context && context.except("errorwatch_client")
      @additional_context = if additional_context
                              JSON.pretty_generate(additional_context) unless additional_context.empty?
                            else
                              @occurrence.context
                            end

      @newer_occurrence = occurrences.select(:id).where(
        "occurred_at > :time OR (occurred_at = :time AND id > :id)",
        time: @occurrence.occurred_at, id: @occurrence.id
      ).order(occurred_at: :asc, id: :asc).first
      @older_occurrence = occurrences.select(:id).where(
        "occurred_at < :time OR (occurred_at = :time AND id < :id)",
        time: @occurrence.occurred_at, id: @occurrence.id
      ).order(occurred_at: :desc, id: :desc).first
    end

    def update
      issue = Issue.find(params[:id])
      status = params[:status]
      return head :unprocessable_entity unless %w[Open Resolved Archived].include?(status)

      issue.update!(status: status)
      redirect_to issue_path(issue)
    end

    def destroy
      issue = Issue.find(params[:id])
      Issue.transaction do
        issue.lock!
        issue.update!(deleted_at: Time.current, active_slot: nil)
      end
      redirect_to issues_path
    end

    def poll
      render partial: "errorwatch/issues/table", locals: { issues: paginated(filtered_issues) }
    end

    private

    def filtered_issues
      @search_params = search_params
      @search = Issue.where(deleted_at: nil).ransack(@search_params)
      apply_time_filter(@search.result(distinct: true)).order(last_seen_at: :desc)
    end

    def search_params
      query = params[:q]
      filters = if query.is_a?(ActionController::Parameters)
                  query.permit(SEARCH_FIELD, :status_eq, :environment_eq, :exception_class_eq).to_h
                elsif query.is_a?(String)
                  { SEARCH_FIELD => query }
                else
                  {}
                end

      %w[environment exception_class status].each do |field|
        filters["#{field}_eq"] ||= params[field] if params[field].is_a?(String)
      end
      filters
    end

    def apply_time_filter(scope)
      cutoff = case params[:time]
               when "today" then Time.current.beginning_of_day
               when "7d" then 7.days.ago
               when "30d" then 30.days.ago
               when "month" then Time.current.beginning_of_month
               when "last_month" then Time.current.last_month.beginning_of_month
               when "quarter" then Time.current.beginning_of_quarter
               when "ytd" then Time.current.beginning_of_year
               end

      cutoff ? scope.where("last_seen_at >= ?", cutoff) : scope
    end

    def paginated(scope)
      page = [params[:page].to_i, 1].max
      scope.limit(25).offset((page - 1) * 25)
    end
  end
end
