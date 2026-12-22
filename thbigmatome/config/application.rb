require_relative "boot"

require "rails/all"

# Require the gems listed in Gemfile, including any gems
# you've limited to :test, :development, or :production.
Bundler.require(*Rails.groups)

module Thbigmatome
  class Application < Rails::Application
    # Initialize configuration defaults for originally generated Rails version.
    config.load_defaults 8.0

    # YJIT は切る（load_defaults 7.2 以降は既定で有効）。
    # 有効だと、全チームの付け替え（cards:swap_to_current）の試運転で 5 回中 3 回落ちた
    # （「hash representation was changed during iteration」か Segmentation fault。Ruby 3.4.4・3.4.13）。
    # 無効でも 8 回中 1 回落ちたので、切っても安全の保証ではない。落ちたら同じコマンドを流し直す。
    # 出どころ: cmd_2034 のリリース手順書 §8-A
    config.yjit = false

    config.session_store :cookie_store, key: "_tohobigmatome_session"
    config.middleware.use ActionDispatch::Cookies
    config.middleware.use ActionDispatch::Session::CookieStore

    # Please, add to the `ignore` list any other `lib` subdirectories that do
    # not contain `.rb` files, or that should not be reloaded or eager loaded.
    # Common ones are `templates`, `generators`, or `middleware`, for example.
    config.autoload_lib(ignore: %w[assets tasks])

    # Configuration for the application, engines, and railties goes here.
    #
    # These settings can be overridden in specific environments using the files
    # in config/environments, which are processed later.
    #
    # config.time_zone = "Central Time (US & Canada)"
    # config.eager_load_paths << Rails.root.join("extras")

    # Only loads a smaller set of middleware suitable for API only apps.
    # Middleware like session, flash, cookies can be added back manually.
    # Skip views, helpers and assets when generating a new resource.
    config.api_only = true

    # 既定ロケールは en のまま（Rails 標準のバリデーション文は英語）。ja.yml にだけある文言（登録の 422・チームの上限・マスタの変更不可など）は、
    # en で引いて見つからない時に ja へ落とす。default_locale を ja にすると、rails-i18n が無いため標準の文言が Translation missing になる。
    config.i18n.fallbacks = { en: [ :ja ] }
  end
end
