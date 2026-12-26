# LP（静的サイト、別ドメイン）の問い合わせモーダルからの受付。
# 保存を先に行い、運営通知と自動返信の失敗は mail_error に記録する。
# メールが落ちても問い合わせ自体は残り、運営画面の未通知件数で気づける。
class InquiriesController < ApplicationController
  allow_unauthenticated_access
  skip_forgery_protection only: %i[create preflight]

  # LPの配信ドメイン（本番ドメインとRenderのURL）。ここ以外からの
  # ブラウザ投稿はCORSで弾く（curl等の直接投稿はハニーポットと検証で受ける）。
  ALLOWED_ORIGINS = %w[
    https://xn--xcke3b8fvf4865a1zhxj3amx2arvc.com
    https://www.xn--xcke3b8fvf4865a1zhxj3amx2arvc.com
    https://invoice-system-lp.onrender.com
  ].freeze

  before_action :set_cors_headers

  def create
    return head :ok if params[:website].present? # ハニーポット（bot）には成功を装う

    inquiry = Inquiry.new(inquiry_params)
    unless inquiry.save
      return render json: { errors: inquiry.errors.full_messages }, status: :unprocessable_entity
    end

    deliver_mails(inquiry)
    render json: { ok: true }, status: :created
  end

  def preflight
    head :ok
  end

  private
    def inquiry_params
      params.permit(:name, :company, :email, :message, :source)
    end

    def deliver_mails(inquiry)
      errors = []
      begin
        InquiryMailer.notify_operator(inquiry).deliver_now
        inquiry.update!(notified_at: Time.current)
      rescue => e
        errors << "運営通知: #{e.class}: #{e.message}"
        Rails.logger.error("[Inquiry] operator notify failed for #{inquiry.id}: #{e.class}: #{e.message}")
      end
      begin
        InquiryMailer.auto_reply(inquiry).deliver_now
      rescue => e
        errors << "自動返信: #{e.class}: #{e.message}"
        Rails.logger.error("[Inquiry] auto reply failed for #{inquiry.id}: #{e.class}: #{e.message}")
      end
      inquiry.update!(mail_error: errors.join("\n")) if errors.any?
    end

    def set_cors_headers
      origin = request.headers["Origin"]
      return unless ALLOWED_ORIGINS.include?(origin)

      response.set_header("Access-Control-Allow-Origin", origin)
      response.set_header("Access-Control-Allow-Methods", "POST, OPTIONS")
      response.set_header("Access-Control-Allow-Headers", "Content-Type")
      response.set_header("Vary", "Origin")
    end
end
