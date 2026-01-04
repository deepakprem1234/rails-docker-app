class HomeController < ApplicationController
  def index
    render json: { message: "Hello, you are on the home page" }
  end
end