# frozen_string_literal: true

json.organizations do
  json.array!(@organizations) do |org|
    json.name org.name
    json.short_name org.short_name
    json.address org.address.presence
    json.city org.city.presence
    json.country org.country&.name
    json.country_code org.country&.code

    json.contact do
      json.email org.email.presence
      json.phone org.phone.presence
      json.url org.url.presence
      json.youtube org.youtube.presence
    end

    json.updated_at org.updated_at.utc.iso8601
  end
end

json.meta do
  json.page @pagy.page
  json.per_page @pagy.limit
  json.total_count @pagy.count
  json.total_pages @pagy.pages
end
