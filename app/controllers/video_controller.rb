# frozen_string_literal: true

class VideoController < ApplicationController
  before_action :authenticate_user!, only: %i[new create destroy]

  # Lists recorded presentations with their thumbnails, events and organizations.
  #
  # Attachments and their blobs are preloaded alongside the event and its
  # organizations so rendering the list does not issue one query per video.
  #
  # @return [void]
  def index
    ahoy.track "Visit Registritaj prezentoj page"
    @videoj = ::Video
      .joins(:evento)
      .includes(bildo_attachment: :blob, evento: :organizations)
      .order("events.date_start DESC")
    @pagy, @videoj = pagy(@videoj, limit: 6)
  end

  def new
    @evento = Event.by_link(params[:event_code])
    redirect_to(root_path, flash: {error: I18n.t("flash.general.unauthorized")}) unless user_can_edit_event?(user: current_user, event: @evento)
  end

  def create
    event = Event.by_link(params[:event_code])
    unless user_can_edit_event?(user: current_user, event: event)
      redirect_to root_path, flash: {error: I18n.t("flash.general.unauthorized")}
      return
    end

    params.permit(:event_code, :video_link, :title, :description, :image)
    new_video = Video.create(evento: event,
      url: params[:video_link],
      title: params[:title],
      description: params[:description])
    if params[:image].present?
      new_video.bildo.attach(params[:image])
    end

    ahoy.track "Add video to event", event_url: event.short_url, video_url: new_video.url
    redirect_to event_url(code: params[:event_code])
  end

  def destroy
    video = Video.find(params[:id])
    if user_can_edit_event?(user: current_user, event: video.evento)
      video.destroy
      ahoy.track "Delete video from event", event_url: video.evento.short_url, video_url: video.url
      flash[:success] = I18n.t("flash.videos.destroyed")
    else
      flash[:error] = I18n.t("flash.videos.unauthorized")
    end
    redirect_back fallback_location: root_path
  end
end
