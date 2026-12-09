Rails.application.routes.draw do
  resource :session
  resources :passwords, param: :token

  # Operator-only sales dashboard (販売先の見える化). Separate login
  # from tenant users; lists every tenant that bought the system.
  namespace :operator do
    root "dashboards#show"
    resource :session, only: %i[ new create destroy ]
    resource :password, only: %i[ edit update ]
    resources :tenants, only: %i[ new create update ]
    resource :test_notification, only: %i[ create ]
  end

  # 公開申込フロー（ログイン不要）と Stripe Webhook、招待用パスワード設定
  resources :signups, only: %i[ new create ] do
    collection do
      get :confirm, action: :confirmation
    end
    collection do
      post :confirm
      get :complete
    end
  end
  post "stripe/webhooks", to: "stripe_webhooks#create"
  get "password_setup/:token", to: "password_setups#edit", as: :password_setup
  patch "password_setup/:token", to: "password_setups#update"

  root "dashboard#index"
  resource :setting, only: %i[ show update ] do
    post :test_smtp
    post :test_html_mail_link
    patch :account
  end
  resources :clients
  resources :units, only: %i[ create ]
  resources :items
  resources :item_categories, only: %i[ new create edit update destroy ] do
    collection { post :reorder }
  end
  resources :documents do
    member do
      get :print
      get :pdf
      get :construction_print
      get :envelope
      get :fax_cover
      get :photos
      post :convert
      post :duplicate
      post :save_as_template
    end
    resource :delivery, only: %i[ new create ], controller: "document_deliveries"
    resources :scheduled_deliveries, only: %i[ create ]
    resources :payments, only: %i[ create edit update destroy ]
    resources :site_photos, only: %i[ create update destroy ] do
      collection { post :reorder }
    end
    resources :site_videos, only: %i[ create update destroy ]
    resources :site_photo_folders, only: %i[ create update destroy ]
    resources :document_sources, only: %i[ create destroy ]
  end
  resources :api_keys, only: %i[ create ] do
    member { post :revoke }
  end

  # AI・外部アプリ向けの窓口（APIキー認証。代理店管理システムと同じ方式）
  namespace :api do
    namespace :v1 do
      resource :ping, only: %i[ show ]
      resource :manual, only: %i[ show ]
      resources :clients, only: %i[ index show create ]
      resources :items, only: %i[ index create ] do
        collection { post :bulk }
        collection { post :bulk_update }
      end
      resources :item_categories, only: [] do
        collection { post :bulk }
      end
      resources :documents, only: %i[ index show create update ] do
        member do
          post :duplicate
          post :deliver
          post :issue
        end
        resources :sources, only: %i[ index show create ], controller: "document_sources"
        resources :site_photos, only: %i[ index create ]
        resources :site_videos, only: %i[ index ]
      end
      resources :photo_reports, only: %i[ show create update ]
    end
  end
  resources :sites, only: %i[ index create ]
  resources :actual_orders, only: %i[ index show update ], param: :document_id
  resources :photo_reports, only: %i[ index new create edit update destroy ] do
    collection { get :search_documents }
    member do
      get :print
      post :reorder
    end
  end
  resources :recurring_documents, except: %i[ show ]
  resources :unpaid_invoices, only: %i[ index ]
  resources :document_deliveries, only: %i[ index ] do
    member do
      post :resend
    end
  end
  resources :scheduled_deliveries, only: %i[ index ] do
    member do
      post :cancel
    end
  end
  resource :html_mail, only: %i[ show create ]
  resources :send_templates, except: %i[ show ]
  resources :document_templates, except: %i[ show ]
  resources :members, only: %i[ index new create ] do
    member do
      post :resend_invite
      post :disable
      post :enable
    end
  end
  resource :report, only: %i[ show ], controller: "reports" do
    get :annual, on: :collection
  end
  # リンク共有：署名付きトークンでログインなしに帳票の印刷画面を見せる
  get "public/documents/:token", to: "public_documents#show", as: :public_document
  # Define your application routes per the DSL in https://guides.rubyonrails.org/routing.html

  # Reveal health status on /up that returns 200 if the app boots with no exceptions, otherwise 500.
  # Can be used by load balancers and uptime monitors to verify that the app is live.
  get "up" => "rails/health#show", as: :rails_health_check

  # Render dynamic PWA files from app/views/pwa/* (remember to link manifest in application.html.erb)
  # get "manifest" => "rails/pwa#manifest", as: :pwa_manifest
  # get "service-worker" => "rails/pwa#service_worker", as: :pwa_service_worker

  # Defines the root path route ("/")
  # root "posts#index"
end
