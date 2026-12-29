class Api::V1::PlayersController < Api::V1::BaseController
  before_action :authorize_commissioner!, only: [ :create, :update, :destroy ]
  def index
    players = Player.includes(player_cards: [ :card_set, :card_image_attachment, :card_image_blob ], cost_players: :cost).all.order(:id)
    # 一覧はコスト欄を画面に出さないので、呼び名の判定（1 人ごとの問い合わせ）はしない
    render json: players, each_serializer: PlayerDetailSerializer, list: true
  end

  def show
    player = Player.includes(player_cards: [ :card_set, :card_image_attachment, :card_image_blob ], cost_players: :cost).find(params[:id])
    render json: player, serializer: PlayerDetailSerializer
  end

  def create
    player = Player.new(player_params)
    if player.save
      render json: player, status: :created
    else
      render json: { errors: player.errors.full_messages }, status: :unprocessable_content
    end
  end

  def update
    player = Player.find(params[:id])
    if player.update(player_params)
      render json: player
    else
      render json: { errors: player.errors.full_messages }, status: :unprocessable_content
    end
  end

  def destroy
    player = Player.find(params[:id])
    player.destroy
    head :no_content
  end

  private

  def player_params
    params.require(:player).permit(
      :name, :number, :short_name, :series
    )
  end
end
