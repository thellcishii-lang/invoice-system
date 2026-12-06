require "test_helper"

class SiteVideosControllerTest < ActionDispatch::IntegrationTest
  setup do
    @tenant = tenants(:one)
    @tenant.update!(edition: "construction", site_photos_enabled: true)
    @document = documents(:estimate_one)
    sign_in_as(users(:one))
  end

  def mp4_upload
    file = Tempfile.new([ "site-video", ".mp4" ])
    file.binmode
    file.write("fake mp4 content")
    file.rewind
    Rack::Test::UploadedFile.new(file.path, "video/mp4")
  end

  def png_upload
    file = Tempfile.new([ "site-poster", ".png" ])
    file.binmode
    file.write(Base64.decode64("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg=="))
    file.rewind
    Rack::Test::UploadedFile.new(file.path, "image/png")
  end

  test "uploads a video with a poster and shows it on the photos page" do
    assert_difference "@document.site_videos.count", 1 do
      post document_site_videos_path(@document), params: { videos: [ mp4_upload ], posters: [ png_upload ] }
    end
    assert_redirected_to photos_document_path(@document)
    video = @document.site_videos.last
    assert video.file.attached?
    assert video.poster.attached?
    assert_equal "video/mp4", video.file.content_type

    get photos_document_path(@document)
    assert_response :success
    assert_match "現場動画", response.body
    assert_match "上限 10本", response.body
  end

  test "rejects non-video files" do
    assert_no_difference "@document.site_videos.count" do
      post document_site_videos_path(@document), params: { videos: [ png_upload ] }
    end
    assert_redirected_to photos_document_path(@document)
  end

  test "videos are blocked without the photo option" do
    @tenant.update!(site_photos_enabled: false)

    assert_no_difference "@document.site_videos.count" do
      post document_site_videos_path(@document), params: { videos: [ mp4_upload ] }
    end
    assert_redirected_to document_path(@document)
  end

  test "free limit is 10 videos, and the 100-video option lifts it to 100" do
    10.times { post document_site_videos_path(@document), params: { videos: [ mp4_upload ] } }
    assert_equal 10, @document.site_videos.count
    assert_equal 0, @tenant.reload.site_videos_remaining

    assert_no_difference "@document.site_videos.count" do
      post document_site_videos_path(@document), params: { videos: [ mp4_upload ] }
    end
    assert_redirected_to photos_document_path(@document)
    assert_match "あと0本まで", flash[:alert]

    @tenant.update!(site_videos_100_enabled: true)
    assert_equal 100, @tenant.reload.site_video_limit
    assert_difference "@document.site_videos.count", 1 do
      post document_site_videos_path(@document), params: { videos: [ mp4_upload ] }
    end
  end

  test "edits a video title and comment, then deletes it" do
    post document_site_videos_path(@document), params: { videos: [ mp4_upload ] }
    video = @document.site_videos.last

    patch document_site_video_path(@document, video),
          params: { site_video: { title: "基礎工事", comment: "コンクリート打設の様子" } }
    video.reload
    assert_equal "基礎工事", video.title
    assert_equal "コンクリート打設の様子", video.comment

    assert_difference "@document.site_videos.count", -1 do
      delete document_site_video_path(@document, video)
    end
  end

  test "tenant video limits follow the option flag" do
    assert_equal true, @tenant.site_videos_available?
    assert_equal 10, @tenant.site_video_limit
    @tenant.update!(site_videos_100_enabled: true)
    assert_equal 100, @tenant.site_video_limit

    @tenant.update!(site_photos_enabled: false)
    assert_equal false, @tenant.site_videos_available?
  end
end
