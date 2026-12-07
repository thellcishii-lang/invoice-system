module Operator
  class TenantsController < BaseController
    # 運営者が手動でテナントを発行する（Stripe決済なし。自社用・検証用など）。
    # SignupProvisioning と同じ形で作るが、申込・決済は通らない。
    def new
      @tenant = Tenant.new(edition: "general", billing_interval: "monthly")
      @user = @tenant.users.build
      @contact_name = nil
    end

    def create
      @tenant = Tenant.new(tenant_params)
      @tenant.billing_status = :active
      # 運営者が手動で発行するテナントは決済を経ないので、既定で自社用（集計対象外）にする。
      @tenant.internal = true
      @contact_name = params[:contact_name].to_s.strip
      @user = @tenant.users.build(
        name: @contact_name,
        email_address: @tenant.email,
        password: SecureRandom.hex(24),
        password_confirmation: nil
      )

      tenant_ok = @tenant.valid?
      user_ok = @user.valid?
      if tenant_ok && user_ok
        @tenant.transaction do
          @tenant.save!
          @user.save!
        end
        SignupMailer.invite(user: @user, token: @user.password_setup_token).deliver_now
        redirect_to operator_root_path,
                    notice: "#{@tenant.name}（#{@tenant.construction? ? '建築' : '一般'}）を作成しました。招待メールを #{@user.email_address} に送りました。"
      else
        render :new, status: :unprocessable_entity
      end
    end

    # 販売先ダッシュボードのボタンから各オプションの ON/OFF を切り替える。
    def update
      tenant = Tenant.find(params[:id])
      if params[:tenant]&.key?(:html_mail_enabled)
        tenant.update!(html_mail_enabled: params.dig(:tenant, :html_mail_enabled) == "true")
        redirect_to operator_root_path,
                    notice: "#{tenant.name} のHTMLメールを #{tenant.html_mail_enabled? ? 'ON' : 'OFF'} にしました。"
      elsif params[:tenant]&.key?(:site_photos_enabled)
        tenant.update!(site_photos_enabled: params.dig(:tenant, :site_photos_enabled) == "true")
        redirect_to operator_root_path,
                    notice: "#{tenant.name} の現場写真を #{tenant.site_photos_enabled? ? 'ON' : 'OFF'} にしました。"
      elsif params[:tenant]&.key?(:site_videos_100_enabled)
        tenant.update!(site_videos_100_enabled: params.dig(:tenant, :site_videos_100_enabled) == "true")
        redirect_to operator_root_path,
                    notice: "#{tenant.name} の動画100本枠を #{tenant.site_videos_100_enabled? ? 'ON' : 'OFF'} にしました。"
      elsif params[:tenant]&.key?(:internal)
        tenant.update!(internal: params.dig(:tenant, :internal) == "true")
        redirect_to operator_root_path,
                    notice: "#{tenant.name} を #{tenant.internal? ? '自社用' : '販売先'} にしました。"
      else
        redirect_to operator_root_path, alert: "切り替える項目がありません。"
      end
    end

    private

    def tenant_params
      params.expect(tenant: [ :name, :email, :edition, :billing_interval ])
    end
  end
end
