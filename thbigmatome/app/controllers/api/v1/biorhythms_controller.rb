module Api
  module V1
    class BiorhythmsController < Api::V1::BaseController
      before_action :authorize_commissioner!, only: [ :create, :update, :destroy ]
      before_action :set_biorhythm, only: [ :update, :destroy ]

      # GET /api/v1/biorhythms
      def index
        @biorhythms = Biorhythm.all.order(:calendar_year, :start_date, :name)
        render json: @biorhythms.to_json
      end

      # POST /api/v1/biorhythms
      def create
        @biorhythm = Biorhythm.new(with_defaults(biorhythm_params))
        if @biorhythm.save
          render json: @biorhythm, status: :created
        else
          render json: { errors: @biorhythm.errors.full_messages }, status: :unprocessable_content
        end
      end

      # PATCH/PUT /api/v1/biorhythms/:id
      def update
        if @biorhythm.update(biorhythm_params)
          render json: @biorhythm
        else
          render json: { errors: @biorhythm.errors.full_messages }, status: :unprocessable_content
        end
      end

      # DELETE /api/v1/biorhythms/:id
      def destroy
        @biorhythm.destroy
        head :no_content
      end

      private

      def set_biorhythm
        @biorhythm = Biorhythm.find(params[:id])
      end

      def biorhythm_params
        params.require(:biorhythm).permit(:name, :kind, :calendar_year, :start_date, :end_date)
      end

      # 画面から作る時に kind・calendar_year を省いても通す（cmd_2020）。kind は名前から（「…土用」は doyo、ほかは sekki）、暦の年は開始日の年
      def with_defaults(attrs)
        attrs = attrs.to_h.symbolize_keys
        attrs[:kind] = (Biorhythm.canonical_name(attrs[:name]).end_with?("土用") ? "doyo" : "sekki") if attrs[:kind].blank?
        attrs[:calendar_year] = (Date.iso8601(attrs[:start_date].to_s).year rescue nil) if attrs[:calendar_year].blank?
        attrs
      end
    end
  end
end
