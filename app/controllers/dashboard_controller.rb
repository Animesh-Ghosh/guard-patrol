class DashboardController < ApplicationController
  def show
    response.headers["Cache-Control"] = "no-store"
    @guards = Guard.order(:id).load
    @snapshot = PositionFeed.snapshot(@guards)
  end
end
