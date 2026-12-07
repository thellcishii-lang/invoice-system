class SettingsController < ApplicationController
  def show
    @tenant = Current.tenant
    @user = Current.user
    @api_keys = Current.tenant.api_keys.order(:id)
  end

  # 自分のログインアドレス・パスワードの変更。パスワードは空欄なら保持する。
  def account
    @user = Current.user
    attrs = params.require(:user).permit(:email_address, :password, :password_confirmation)
    attrs.delete(:password) if attrs[:password].blank?
    attrs.delete(:password_confirmation) if attrs[:password_confirmation].blank?

    if @user.update(attrs)
      redirect_to setting_path, notice: "ログイン情報を保存しました。"
    else
      @tenant = Current.tenant
      @api_keys = Current.tenant.api_keys.order(:id)
      render :show, status: :unprocessable_entity
    end
  end

  def test_html_mail_link
    @tenant = Current.tenant
    unless @tenant.html_mail_linked?
      return redirect_to setting_path, alert: "連動キーが未入力です。先に保存してください。"
    end

    result = HtmlMailLinkClient.new(@tenant).check
    if result.ok?
      redirect_to setting_path, notice: "HTMLメールと接続できました（#{result.account_name}）。"
    else
      redirect_to setting_path, alert: "HTMLメールに接続できませんでした：#{result.error}"
    end
  end

  def test_smtp
    @tenant = Current.tenant
    unless @tenant.smtp_configured?
      return redirect_to setting_path, alert: "SMTP設定が未入力です。先に保存してください。"
    end

    SmtpTestMailer.test_email(@tenant).deliver_now
    redirect_to setting_path, notice: "テストメールを #{@tenant.email} に送信しました。"
  rescue StandardError => e
    redirect_to setting_path, alert: "テスト送信に失敗しました：#{e.message}"
  end

  def update
    @tenant = Current.tenant

    permitted = begin
      tenant_params
    rescue ActionController::ParameterMissing
      # チェックボックスだけの送信など、対象キーが無い場合は空として扱う
      ActionController::Parameters.new
    end
    # パスワードが空欄なら、保存済みのものを保持する
    permitted.delete(:smtp_password) if permitted[:smtp_password].blank?
    permitted.delete(:html_mail_link_key) if permitted[:html_mail_link_key].blank?

    unless @tenant.update(permitted)
      # 失敗時の再描画では _api_keys パーシャルが @api_keys を、
      # ログイン情報欄が @user を使うので、ここで用意する
      @api_keys = Current.tenant.api_keys.order(:id)
      @user = Current.user
      return render :show, status: :unprocessable_entity
    end

    if params.dig(:tenant, :clear_smtp) == "1"
      @tenant.clear_smtp!
    end

    if params.dig(:tenant, :clear_html_mail_link) == "1"
      @tenant.clear_html_mail_link!
    end

    if params.dig(:tenant, :document_color_reset) == "1"
      @tenant.update(document_color: nil)
    end

    if params.dig(:tenant, :remove_seal_flag) == "1"
      @tenant.remove_seal
    elsif params.dig(:tenant, :seal_image).present?
      unless @tenant.attach_seal(params[:tenant][:seal_image])
        @api_keys = Current.tenant.api_keys.order(:id)
        @user = Current.user
        return render :show, status: :unprocessable_entity
      end
    end

    if params.dig(:tenant, :remove_logo_flag) == "1"
      @tenant.remove_logo
    elsif params.dig(:tenant, :logo_image).present?
      unless @tenant.attach_logo(params[:tenant][:logo_image])
        @api_keys = Current.tenant.api_keys.order(:id)
        @user = Current.user
        return render :show, status: :unprocessable_entity
      end
    end

    redirect_to setting_path, notice: "設定を保存しました。"
  end

  private
    def tenant_params
      params.expect(tenant: %i[ name edition invoice_registration_number postal_code address phone email
                                bank_name bank_branch bank_account_type bank_account_number bank_account_holder
                                logo_placement logo_alignment
                                document_number_prefix tax_rounding tax_display
                                document_color document_striped document_pattern
                                envelope_size envelope_direction envelope_sender envelope_logo
                                fiscal_year_end_month
                                smtp_host smtp_port smtp_username smtp_password smtp_from_address
                                html_mail_link_key api_enabled ])
    end
end
