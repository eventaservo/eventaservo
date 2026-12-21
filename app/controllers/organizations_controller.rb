# frozen_string_literal: true

class OrganizationsController < ApplicationController
  before_action :authenticate_user!, only: %i[new create edit update estrighu forighu aldoni_uzanton]
  before_action :set_organization, only: %i[show edit update]

  # Listigas ĉiujn organizojn
  #
  # @return [void]
  def index
    @organizoj = Organization.includes(logo_attachment: :blob).order(:name)

    @organizoj = @organizoj.search(params[:serchi]) if params[:serchi].present?

    @pagy, @organizoj = pagy(@organizoj)
    load_organization_counts
  end

  # Searches organizations via an AJAX response.
  #
  # @return [void]
  def search
    respond_to :js
    @organizoj = Organization.includes(logo_attachment: :blob).order(:name)
    @organizoj = @organizoj.search(params[:serchi])
    @pagy, @organizoj = pagy(@organizoj)
    load_organization_counts
  end

  # Shows organization details and associated events.
  #
  # @return [void]
  def show
    eventoj = Event.includes(:country).preload(:organizations).by_organization(params[:short_name])

    future_events_scope = eventoj.venontaj.order(date_start: :asc)
    @pagy_future, @future_events = pagy(future_events_scope, limit: 20, page_key: "venontaj_pagho")

    past_events_scope = eventoj.pasintaj.includes(:reports).order(date_start: :desc)
    @pagy, @past_events = pagy(past_events_scope, limit: 20, page_key: "page")

    reports_scope = eventoj.pasintaj.with_reports.includes(:country, reports: :user).order(date_start: :desc)
    @pagy_reports, @events_with_reports = pagy(reports_scope, limit: 20, page_key: "raportoj_pagho")

    if params["iframe"].present?
      response.headers.delete("X-Frame-Options")
      render :show, layout: "iframe"
    else
      render :show
    end
  end

  def new
    @organizo = Organization.new
  end

  def edit
  end

  def create
    @organizo = Organization.new(organization_params)
    if @organizo.save
      @organizo.organization_users.create(user: current_user, admin: true)
      ahoy.track "Create organization", organization: @organizo.name
      Logs::Create.call(text: "Created organization #{@organizo.name}", user: current_user, loggable: @organizo)
      redirect_to organization_url(short_name: @organizo.short_name), flash: {notice: I18n.t("flash.organizations.created")}
    else
      render :new
    end
  end

  def update
    if @organizo.update(organization_params)
      @organizo.logo.purge if params[:delete_logo] == "true"
      ahoy.track "Update organization", organization: @organizo.name
      Logs::Create.call(text: "Organization updated", user: current_user, loggable: @organizo)
      redirect_to organization_url(short_name: @organizo.short_name), notice: I18n.t("flash.organizations.updated")
    else
      render :edit
    end
  end

  def aldoni_uzanton
    uzanto = User.find_by(id: params[:id])
    organizo = Organization.find_by_short_name(params[:organization_short_name])
    redirect_to organizations_url, flash: {error: I18n.t("flash.general.unauthorized_action")} and return unless current_user.admin_of?(organizo)

    redirect_to organization_url(short_name: organizo.short_name), flash: {error: I18n.t("flash.users.not_found")} and return if uzanto.nil?

    OrganizationUser.create(organization_id: organizo.id, user_id: uzanto.id)
    ahoy.track "Add user to organization", organization: organizo.name, user: uzanto.name
    Logs::Create.call(text: "Added #{uzanto.name} to organization", user: current_user, loggable: organizo, metadata: {member_id: uzanto.id})
    redirect_to organization_url(short_name: organizo.short_name), flash: {success: I18n.t("flash.organizations.user_added")}
  end

  def estrighu
    organizo = Organization.find_by_short_name(params[:organization_short_name])
    redirect_to organizations_url, flash: {error: I18n.t("flash.general.unauthorized_action")} and return unless current_user.admin_of?(organizo)

    uzanto = User.find_by_username(params[:username])
    ou = OrganizationUser.find_by(organization_id: organizo.id, user_id: uzanto.id)
    ou.update(admin: !ou.admin)
    ahoy.track "Change user admin of organization", organization: organizo.name, user: uzanto.name
    Logs::Create.call(text: "Changed admin status for #{uzanto.name}", user: current_user, loggable: organizo, metadata: {member_id: uzanto.id})
    redirect_to organization_url(short_name: organizo.short_name), flash: {success: I18n.t("flash.general.success")}
  end

  # Forigas uzanton el organizo
  # /o/:organization_short_name/forighu/:username
  #
  def forighu
    organizo = Organization.find_by_short_name(params[:organization_short_name])
    redirect_to organizations_url, flash: {error: I18n.t("flash.general.unauthorized_action")} and return unless current_user.admin_of?(organizo)

    uzanto = User.find_by_username(params[:username])
    ou = OrganizationUser.find_by(organization_id: organizo.id, user_id: uzanto.id)
    ou.destroy
    ahoy.track "Remover user from organization", organization: organizo.name, user: uzanto.name
    Logs::Create.call(text: "Removed #{uzanto.name} from organization", user: current_user, loggable: organizo, metadata: {member_id: uzanto.id})
    redirect_to organization_url(short_name: organizo.short_name), flash: {success: I18n.t("flash.general.success")}
  end

  private

  # Preloads member and event counts for the paginated organizations with two
  # grouped queries instead of issuing one COUNT per organization while rendering.
  #
  # @return [void]
  def load_organization_counts
    organization_ids = @organizoj.map(&:id)

    @member_counts = User.joins(:organization_users)
      .where(organization_users: {organization_id: organization_ids})
      .group("organization_users.organization_id").count
    @event_counts = Event.joins(:organization_events)
      .where(organization_events: {organization_id: organization_ids})
      .group("organization_events.organization_id").count
  end

  def set_organization
    @organizo = Organization.find_by(short_name: params[:short_name])

    redirect_to root_path, flash: {error: I18n.t("flash.organizations.not_found")} if @organizo.nil?
  end

  def organization_params
    params.require(:organization).permit(:name, :short_name, :logo, :email, :url, :country_id, :city, :address,
      :description, :phone, :youtube, :display_flag)
  end
end
