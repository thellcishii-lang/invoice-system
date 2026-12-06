module Api
  module V1
    class SiteVideosController < Api::BaseController
      def index
        return unless require_scope(:read)

        site = current_tenant.documents.find(params.expect(:document_id)).root_estimate
        return render json: { error: "現場（見積書）に紐づいていません" }, status: :unprocessable_entity if site.nil?

        videos = site.site_videos.includes(file_attachment: :blob, poster_attachment: :blob)
        render json: {
          site: { document_id: site.id, title: site.title },
          videos: videos.map do |video|
            {
              id: video.id, title: video.title, comment: video.comment,
              content_type: video.file.attached? ? video.file.content_type : nil,
              byte_size: video.file.attached? ? video.file.byte_size : nil,
              video_url: video.file.attached? ? rails_blob_url(video.file, disposition: "inline") : nil,
              poster_url: video.poster.attached? ? rails_blob_url(video.poster, disposition: "inline") : nil
            }
          end,
          limit: current_tenant.site_video_limit,
          remaining: current_tenant.site_videos_remaining
        }
      end
    end
  end
end
