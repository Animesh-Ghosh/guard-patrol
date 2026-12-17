Rails.application.routes.draw do
  root "dashboard#show"
  get "positions/stream", to: "position_streams#show", as: :position_stream
  get "up" => "rails/health#show", as: :rails_health_check
end
