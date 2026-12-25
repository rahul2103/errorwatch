module Errorwatch
  class IssuesController < ApplicationController
    def index
      @issues = paginated(filtered_issues)
    end

    def show
      @issue = Issue.includes(:occurrences).find(params[:id])
      @occurrences = paginated(@issue.occurrences.order(occurred_at: :desc))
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
      render partial: "issues/table", locals: { issues: paginated(filtered_issues) }
    end

    private

    def filtered_issues
      scope = Issue.where(deleted_at: nil)
      scope = scope.where(environment: params[:environment]) if params[:environment].present?
      scope = scope.where(exception_class: params[:exception_class]) if params[:exception_class].present?
      scope = scope.where(status: params[:status]) if params[:status].present?
      scope.order(last_seen_at: :desc)
    end

    def paginated(scope)
      page = [params[:page].to_i, 1].max
      scope.limit(25).offset((page - 1) * 25)
    end
  end
end
