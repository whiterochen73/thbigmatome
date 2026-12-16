require 'rails_helper'

RSpec.describe 'Api::V1::AuthController', type: :request do
  let(:password) { 'password123' }
  let(:user) { create(:user, password: password) }

  describe 'POST /api/v1/auth/login' do
    context '正しい認証情報の場合' do
      it '200を返し、ユーザー情報とセッションが設定される' do
        post '/api/v1/auth/login', params: { name: user.name, password: password }, as: :json

        expect(response).to have_http_status(:ok)
        json = JSON.parse(response.body)
        expect(json['user']['id']).to eq(user.id)
        expect(json['user']['name']).to eq(user.name)
        expect(json['message']).to eq('ログイン成功')
      end

      it 'ログイン後にcurrent_userが取得できる' do
        post '/api/v1/auth/login', params: { name: user.name, password: password }, as: :json
        get '/api/v1/auth/current_user'

        expect(response).to have_http_status(:ok)
        json = JSON.parse(response.body)
        expect(json['user']['id']).to eq(user.id)
      end
    end

    context '不正なパスワードの場合' do
      it '401を返す' do
        post '/api/v1/auth/login', params: { name: user.name, password: 'wrong_password' }, as: :json

        expect(response).to have_http_status(:unauthorized)
        json = JSON.parse(response.body)
        expect(json['error']).to be_present
      end
    end

    context '存在しないユーザーの場合' do
      it '401を返す' do
        post '/api/v1/auth/login', params: { name: 'nonexistent_user', password: password }, as: :json

        expect(response).to have_http_status(:unauthorized)
        json = JSON.parse(response.body)
        expect(json['error']).to be_present
      end
    end
  end

  describe 'POST /api/v1/auth/logout' do
    context 'ログイン済みの場合' do
      before do
        post '/api/v1/auth/login', params: { name: user.name, password: password }, as: :json
      end

      it 'ログアウトに成功する' do
        post '/api/v1/auth/logout', as: :json

        expect(response).to have_http_status(:ok)
        json = JSON.parse(response.body)
        expect(json['message']).to eq('ログアウトしました')
      end

      it 'ログアウト後にcurrent_userが取得できなくなる' do
        post '/api/v1/auth/logout', as: :json
        get '/api/v1/auth/current_user'

        expect(response).to have_http_status(:unauthorized)
      end
    end
  end

  describe 'GET /api/v1/auth/current_user' do
    context '認証済みの場合' do
      before do
        post '/api/v1/auth/login', params: { name: user.name, password: password }, as: :json
      end

      it 'ユーザー情報を返す' do
        get '/api/v1/auth/current_user'

        expect(response).to have_http_status(:ok)
        json = JSON.parse(response.body)
        expect(json['user']['id']).to eq(user.id)
        expect(json['user']['name']).to eq(user.name)
        expect(json['user']['role']).to eq('player')
      end
    end

    context 'commissionerユーザーの場合' do
      let(:commissioner_user) { create(:user, :commissioner, password: password) }

      before do
        post '/api/v1/auth/login', params: { name: commissioner_user.name, password: password }, as: :json
      end

      it 'roleがcommissionerとして返される' do
        get '/api/v1/auth/current_user'

        expect(response).to have_http_status(:ok)
        json = JSON.parse(response.body)
        expect(json['user']['role']).to eq('commissioner')
      end
    end

    context '未認証の場合' do
      it '401を返す' do
        get '/api/v1/auth/current_user'

        expect(response).to have_http_status(:unauthorized)
        json = JSON.parse(response.body)
        expect(json['error']).to be_present
      end
    end
  end

  # ログインの回数制限（cmd_2025）。test の Rails.cache は null_store で数えないため、同じ object の increment を memory store に向ける
  describe 'POST /api/v1/auth/login の回数制限' do
    let(:store) { ActiveSupport::Cache::MemoryStore.new }

    before do
      allow(Rails.cache).to receive(:increment) { |*args, **opts| store.increment(*args, **opts) }
    end

    def attempt(name: user.name, pw: 'wrong_password', ip: '203.0.113.10')
      post '/api/v1/auth/login', params: { name: name, password: pw }, as: :json,
                                 headers: { 'REMOTE_ADDR' => ip }
    end

    it '同じ IP から 10 回までは通常どおり 401 を返し、11 回目から 429 になる' do
      10.times do
        attempt
        expect(response).to have_http_status(:unauthorized)
      end

      attempt
      expect(response).to have_http_status(:too_many_requests)
      expect(response.parsed_body['error']).to be_present
    end

    it '制限中は正しいパスワードでもログインできない（総当たりの当たりを通さない）' do
      10.times { attempt }
      attempt(pw: password)
      expect(response).to have_http_status(:too_many_requests)
      get '/api/v1/auth/current_user'
      expect(response).to have_http_status(:unauthorized)
    end

    it '別の IP は数えが別' do
      10.times { attempt }
      attempt(ip: '203.0.113.20', pw: password)
      expect(response).to have_http_status(:ok)
    end

    it '10 回以内なら成功したログインは通る' do
      9.times { attempt }
      attempt(pw: password)
      expect(response).to have_http_status(:ok)
    end

    it 'ログイン以外（logout・current_user）は数えない' do
      12.times { get '/api/v1/auth/current_user', headers: { 'REMOTE_ADDR' => '203.0.113.10' } }
      attempt(pw: password)
      expect(response).to have_http_status(:ok)
    end
  end
end
