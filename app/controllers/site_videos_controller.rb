class SiteVideosController < ApplicationController
  before_action :set_document
  before_action :require_site_videos

  # 動画を追加する。代表フレーム（poster）はブラウザ側で切り出して
  # files[] と同じ順番で posters[] に入れて送られてくる。
  def create
    unless SiteVideo.storage_ready?
      return redirect_to photos_document_path(@document),
                          alert: "動画の保存先（Cloudflare R2）がまだ設定されていません。運営に設定を依頼してください。"
    end

    remaining = Current.tenant.site_videos_remaining
    files = Array(params[:videos]).reject(&:blank?)
    if files.empty?
      return redirect_to photos_document_path(@document), alert: "動画ファイルを選んでください。"
    end
    if files.size > remaining
      return redirect_to photos_document_path(@document),
                          alert: "動画はあと#{remaining}本までです（上限#{Current.tenant.site_video_limit}本）。" \
                                 "100本枠（月額1,000円）の追加は運営へご連絡ください。"
    end

    posters = Array(params[:posters])
    created = 0
    files.each_with_index do |file, index|
      video = @document.site_videos.build(tenant: Current.tenant)
      video.file.attach(file)
      poster = posters[index]
      video.poster.attach(poster) if poster.present?
      created += 1 if video.save
    end
    if created > 0
      redirect_to photos_document_path(@document), notice: "動画を#{created}本追加しました。"
    else
      redirect_to photos_document_path(@document), alert: "動画を追加できませんでした。動画ファイル（mp4 / mov / webm など）を選んでください。"
    end
  end

  def update
    video = @document.site_videos.find(params[:id])
    video.title = params.dig(:site_video, :title)
    video.comment = params.dig(:site_video, :comment)
    video.save!
    redirect_to photos_document_path(@document), notice: "動画を更新しました。"
  end

  def destroy
    video = @document.site_videos.find(params[:id])
    video.destroy
    redirect_to photos_document_path(@document), notice: "動画を削除しました。"
  end

  private

  def set_document
    @document = Current.tenant.documents.find(params[:document_id])
  end

  def require_site_videos
    return if @document.estimate? && Current.tenant.site_videos_available?

    redirect_to @document, alert: "現場動画は建築版の現場写真オプションの機能です。"
  end
end
