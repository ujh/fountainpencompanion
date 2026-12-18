require "sidekiq/web"
require "sidekiq-scheduler/web"
require "sidekiq/throttled/web"

Rails.application.routes.draw do
  get "up" => "rails/health#show", :as => :rails_health_check
  post "csp-reports" => "csp_reports#create", :as => :csp_reports

  namespace "apipie", path: Apipie.configuration.doc_base_url do
    get "apipie_checksum", to: "apipies#apipie_checksum", format: "json"
    constraints version: %r{[^/]+}, resource: %r{[^/]+}, method: %r{[^/]+} do
      get "(:version)/(:resource)/(:method)", to: "apipies#index", as: :apipie
    end
  end
  mount LetterOpenerWeb::Engine, at: "/letter_opener" if Rails.env.development?

  devise_for :users,
             format: false,
             controllers: {
               registrations: "users/registrations",
               sessions: "custom_sessions",
               magic_links: "custom_magic_links"
             }

  resource :csrf_token, only: [:show]

  resource :dashboard, only: [:show] do
    resources :widgets, only: [:show]
    post "widgets/pen_and_ink_suggestion", to: "widgets#start_pen_and_ink_suggestion"
  end
  resources :pages, only: [:show]
  resources :blog, only: %i[index show] do
    collection { get "feed", defaults: { format: "rss" } }
  end

  resources :reading_statuses, only: [:update]
  resources :collected_inks, only: %i[index edit update new create destroy] do
    collection { get "import" }
    member do
      post "archive"
      post "unarchive"
    end
  end
  namespace :collected_inks do
    resources :add, only: [:create]
  end

  resources :collected_pens, only: %i[index edit update new create] do
    collection { get "import" }
    member { post "archive" }
  end
  resources :collected_pens_archive, only: %i[index edit update destroy] do
    member { post "unarchive" }
  end
  resources :currently_inked do
    member do
      post "archive"
      post "refill"
    end
    resource :usage_record, only: [:create]
  end
  resources :currently_inked_archive, only: %i[index edit update destroy] do
    member { post "unarchive" }
  end

  resources :usage_records, only: %i[index destroy edit update]

  resources :brands, only: %i[index edit update show] do
    resource :history, only: [:show]
    resources :inks, only: %i[show edit update] do
      member do
        get "edit_name"
        get "edit_colors"
      end
      resources :ink_review_submissions, only: [:create]
    end
  end

  resources :ink_reviews, only: [] do
    resource :love, only: %i[create destroy], controller: "ink_review_loves"
    resource :report, only: :create, controller: "ink_review_reports"
    resource :visit, only: :show, controller: "ink_review_visits"
  end

  resources :pen_brands, only: %i[index show] do
    resources :pen_models, only: %i[show] do
      resources :pen_variants, only: %i[show]
    end
  end
  resources :pen_models, only: %i[index show] do
    resource :report, only: :create, controller: "pen_model_reports"
  end
  resources :pen_variants, only: %i[show] do
    resource :report, only: :create, controller: "pen_variant_reports"
  end

  resources :inks, only: %i[index show] do
    resource :history, only: [:show]
    resource :report, only: :create, controller: "ink_reports"
  end
  namespace :pens do
    resources :brands, only: [:index]
    resources :models, only: [:index]
    resources :nibs, only: [:index]
  end
  resource :account, only: %i[show edit update]
  resource :account_deletion, only: %i[create show destroy]
  get "patreon/connect", to: "patreon_connections#connect", as: :patreon_connect
  get "patreon/callback", to: "patreon_connections#callback", as: :patreon_callback
  delete "patreon/disconnect", to: "patreon_connections#destroy", as: :patreon_disconnect
  resources :authentication_tokens, only: %i[index create destroy]

  resources :users, only: %i[index show]

  get "year_in_review/:year",
      to: "year_in_reviews#show",
      as: :year_in_review,
      constraints: {
        year: /\d{4}/
      }
  get "year_in_review/:year/community",
      to: "year_in_review_communities#show",
      as: :year_in_review_community,
      constraints: {
        year: /\d{4}/,
        format: /html|svg/
      }
  patch "year_in_review/:year/share",
        to: "year_in_review_shares#update",
        as: :year_in_review_share,
        constraints: {
          year: /\d{4}/
        }
  delete "year_in_review/:year/share",
         to: "year_in_review_shares#destroy",
         constraints: {
           year: /\d{4}/
         }
  get "y/:token",
      to: "shared_year_in_reviews#show",
      as: :shared_year_in_review,
      constraints: {
        token: /[1-9A-HJ-NP-Za-km-z]+/,
        format: /html|svg|png/
      }

  resources :reviews, only: [] do
    collection do
      get "missing"
      get "my_missing"
    end
  end

  resources :descriptions, only: [] do
    collection do
      get "missing"
      get "my_missing"
    end
  end

  namespace :api do
    namespace :v1 do
      resources :brands, only: %i[index show]
      resources :inks, only: [:index]
      resources :collected_inks, only: %i[index show create update destroy]
      resources :collected_pens, only: [:index]
      resources :currently_inked, only: [:index]
    end
  end

  namespace :admins do
    resource :dashboard, only: [:show]
    resource :patreon, only: [:show], controller: "patreon"
    resources :agent_logs, only: [:index]
    resources :csp_reports, only: [:index]
    resources :error_reports, only: %i[index show update] do
      resources :entries, only: [:create], controller: "error_reports/entries"
    end
    namespace :agents do
      resources :ink_clusterer, only: %i[index destroy update]
    end
    resources :stats, only: [:show]
    resources :users, only: %i[index show update destroy] do
      collection { get "to_review" }
      member do
        post "become"
        post "ink_import"
        post "pen_import"
        post "currently_inked_import"
        put "approve"
      end
    end
    resources :graphs, only: [:show]
    resources :brand_clusters, only: %i[index new create update]
    resources :macro_clusters, only: %i[index create update destroy show]
    resources :micro_clusters, only: %i[index update] do
      collection { get "ignored" }
      member { delete "unassign" }
    end

    namespace :pens do
      resources :micro_clusters, only: %i[index update] do
        collection { get "ignored" }
        member { delete "unassign" }
      end
      resources :model_variants, only: %i[index create show destroy]
      resources :models, only: %i[index create show destroy]
      resources :model_micro_clusters, only: %i[index update] do
        collection { get "ignored" }
        member { delete "unassign" }
      end
      resources :brand_clusters, only: %i[index new create update]
    end

    resources :blog_posts do
      member { put "publish" }
    end
    resources :reviews, only: %i[index update destroy] do
    end
    namespace :reviews do
      resources :missing, only: %i[index show] do
        member { post "add" }
      end
    end
    resources :review_feeds, only: %i[index new create edit update] do
      member do
        patch "ignore"
        patch "enable"
      end
    end
    namespace :descriptions do
      resources :brands, only: [:index]
      resources :inks, only: [:index]
    end
    resources :year_in_reviews, only: [:index]
    get "year_in_reviews/:year/users/:user_id",
        to: "year_in_reviews#show",
        as: :year_in_review_user,
        constraints: {
          year: /\d{4}/
        }
  end

  authenticate :user, ->(user) { user.admin? } do
    mount Sidekiq::Web => "/admins/sidekiq"
    mount PgHero::Engine, at: "/admins/pghero"
  end

  root "pages#show", id: "home"
end
