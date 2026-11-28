# Rails.application.config.middleware.insert_before 0, Rack::Cors, debug: true, logger: (-> { Rails.logger }) do
Rails.application.config.middleware.insert_before 0, Rack::Cors do
  allow do
    origins "*"
    resource "/api/*",
      headers: :any,
      expose: %w[Deprecation],
      methods: %i[get post delete put patch options head],
      "Access-Control-Allow-Credentials": true
  end
end
