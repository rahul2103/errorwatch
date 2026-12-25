Errorwatch::Engine.routes.draw do
  resources :issues, only: [:index, :show, :update, :destroy]
  get "poll", to: "issues#poll"
  root to: "issues#index"
end
