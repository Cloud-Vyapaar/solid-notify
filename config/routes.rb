# frozen_string_literal: true

SolidNotify::Engine.routes.draw do
  namespace :webhooks do
    post "twilio/status", to: "twilio#status"
    post "telegram/update", to: "telegram#update"
    post "telegram/:secret_token", to: "telegram#update"
  end
end