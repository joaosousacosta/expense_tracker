Rails.application.routes.draw do
  resource :session, only: %i[ new create destroy ]
  resource :registration, only: %i[ new create ]
  resources :passwords, only: %i[ new create ]
  # The emailed token is a parameter, never part of the path: the log filters only cover parameters
  resource :password, only: %i[ edit update ]
  resource :sign_in_link, only: %i[ show create ]
  namespace :two_factor do
    resource :challenge, only: %i[ new create ]
    resource :setup, only: %i[ new create ]
    resource :replacement, only: %i[ new create edit update ]
  end
  resource :recovery_codes, only: %i[ show create ]
  get "dashboard/index"
  resources :entries do
    resource :receipt, only: %i[ show create destroy ] do
      get :thumbnail
    end
  end
  resource :quick_entry, only: :create
  resources :recurring_entries, except: :show
  resource :insights, only: :show, controller: "insights"
  resources :savings_goals do
    resources :contributions, only: %i[ create destroy ], controller: "savings_contributions"
  end
  resources :categorization_rules, except: :show do
    resource :position, only: :update, controller: "categorization_rule_positions"
  end
  resources :imports, only: %i[ index new create show update destroy ] do
    resources :rows, only: %i[ edit update ], controller: "import_rows"
    resource :bulk_category, only: :create, controller: "import_bulk_categories"
    resource :confirmation, only: :create, controller: "import_confirmations"
  end
  resources :categories
  # Define your application routes per the DSL in https://guides.rubyonrails.org/routing.html

  # Reveal health status on /up that returns 200 if the app boots with no exceptions, otherwise 500.
  # Can be used by load balancers and uptime monitors to verify that the app is live.
  get "up" => "rails/health#show", as: :rails_health_check

  # Render dynamic PWA files from app/views/pwa/* (remember to link manifest in application.html.erb)
  # get "manifest" => "rails/pwa#manifest", as: :pwa_manifest
  # get "service-worker" => "rails/pwa#service_worker", as: :pwa_service_worker

  # Defines the root path route ("/")
  # root "posts#index"
  root "dashboard#index"

  mount LetterOpenerWeb::Engine, at: "/letter_opener" if Rails.env.development?

  # Last: where Rails would show its own "No route matches" screen, answer as production does.
  # Not a controller, which would ask for a sign in or for a form token first.
  if Rails.application.config.consider_all_requests_local
    error_pages = ActionDispatch::PublicExceptions.new(Rails.public_path)
    match "*path", via: :all, format: false, to: ->(env) { error_pages.call(env.merge("PATH_INFO" => "/404")) }
  end
end
