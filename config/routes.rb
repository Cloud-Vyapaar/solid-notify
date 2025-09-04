# frozen_string_literal: true

SolidNotify::Engine.routes.draw do
  namespace :webhooks do
    post "twilio", to: "twilio#create"
    post "telegram", to: "telegram#create"
    post "whatsapp", to: "whatsapp#create"
  end
end