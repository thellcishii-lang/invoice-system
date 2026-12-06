module Operator
  class TenantsController < BaseController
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
      else
        redirect_to operator_root_path, alert: "切り替える項目がありません。"
      end
    end
  end
end
