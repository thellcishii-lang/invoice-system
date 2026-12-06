require "test_helper"

class PhotoReportsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @tenant = tenants(:one)
    @tenant.update!(edition: "construction", site_photos_enabled: true)
    @document = documents(:estimate_one)
    sign_in_as(users(:one))
  end

  def png_upload
    file = Tempfile.new([ "site-photo", ".png" ])
    file.binmode
    file.write(Base64.decode64("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg=="))
    file.rewind
    Rack::Test::UploadedFile.new(file.path, "image/png")
  end

  def add_photo(title: nil, comment: nil)
    post document_site_photos_path(@document), params: { images: [ png_upload ] }
    photo = @document.site_photos.last
    photo.update!(title: title, comment: comment) if title || comment
    photo
  end

  test "creates a report from the chosen photos in tap order and prints it" do
    first = add_photo(title: "外壁 完成", comment: "完成した外壁")
    second = add_photo(title: "足場", comment: "足場の様子")

    assert_difference "PhotoReport.count", 1 do
      post photo_reports_path, params: { document_id: @document.id, photo_ids: [ second.id, first.id ], from_new: "1" }
    end
    report = PhotoReport.last
    assert_redirected_to edit_photo_report_path(report)
    assert_equal [ second.id, first.id ], report.photo_report_items.map(&:site_photo_id)

    get print_photo_report_path(report)
    assert_response :success
    assert_match "写真報告書", response.body
    assert_match ERB::Util.html_escape(@document.title), response.body
    assert_match "外壁 完成", response.body
    assert response.body.index("足場の様子") < response.body.index("完成した外壁")
    assert_no_match "photo-report-grid cols-1", response.body
  end

  test "update changes layout, page breaks and removes photos" do
    first = add_photo
    second = add_photo
    post photo_reports_path, params: { document_id: @document.id, photo_ids: [ first.id, second.id ] }
    report = PhotoReport.last
    first_item = report.photo_report_items.find_by(site_photo: first)
    second_item = report.photo_report_items.find_by(site_photo: second)

    patch photo_report_path(report), params: {
      photo_report: { title: "完了報告書", layout: "single" },
      page_break_submit: "1", page_break_ids: [ second_item.id ], remove_ids: []
    }
    report.reload
    assert_equal "完了報告書", report.title
    assert report.single_column?
    assert_equal [ false, true ], report.photo_report_items.map(&:page_break)

    get print_photo_report_path(report)
    assert_equal 2, response.body.scan('class="photo-report-grid cols-1"').size
    assert_match "break-before: page", response.body

    patch photo_report_path(report), params: {
      photo_report: { title: "完了報告書", layout: "single" },
      page_break_submit: "1", remove_ids: [ first_item.id ]
    }
    assert_equal [ second.id ], report.reload.photo_report_items.map(&:site_photo_id)
  end

  test "creating again with a report id replaces its photos (reselect)" do
    first = add_photo
    second = add_photo
    post photo_reports_path, params: { document_id: @document.id, photo_ids: [ first.id ] }
    report = PhotoReport.last

    assert_no_difference "PhotoReport.count" do
      post photo_reports_path, params: { document_id: @document.id, photo_ids: [ second.id, first.id ], report_id: report.id }
    end
    assert_equal [ second.id, first.id ], report.reload.photo_report_items.map(&:site_photo_id)
  end

  test "reorder rewrites the report photo order" do
    first = add_photo
    second = add_photo
    post photo_reports_path, params: { document_id: @document.id, photo_ids: [ first.id, second.id ] }
    report = PhotoReport.last
    first_item = report.photo_report_items.find_by(site_photo: first)
    second_item = report.photo_report_items.find_by(site_photo: second)

    post reorder_photo_report_path(report), params: { ids: [ second_item.id, first_item.id ] }, as: :json
    assert_response :success
    assert_equal [ second.id, first.id ], report.reload.photo_report_items.map(&:site_photo_id)
  end

  def mp4_upload
    file = Tempfile.new([ "site-video", ".mp4" ])
    file.binmode
    file.write("fake mp4 content")
    file.rewind
    Rack::Test::UploadedFile.new(file.path, "video/mp4")
  end

  def add_video(title: nil)
    post document_site_videos_path(@document), params: { videos: [ mp4_upload ], posters: [ png_upload ] }
    video = @document.site_videos.last
    video.update!(title: title) if title
    video
  end

  test "creates a report mixing photos and videos in tap order and prints the video as a poster" do
    photo = add_photo(title: "外壁 完成")
    video = add_video(title: "足場の動画")

    assert_difference "PhotoReport.count", 1 do
      post photo_reports_path, params: { document_id: @document.id, media_ids: [ "video:#{video.id}", "photo:#{photo.id}" ], from_new: "1" }
    end
    report = PhotoReport.last
    assert_redirected_to edit_photo_report_path(report)
    assert_equal [ video.id, nil ], report.photo_report_items.map(&:site_video_id)
    assert_equal [ nil, photo.id ], report.photo_report_items.map(&:site_photo_id)

    get print_photo_report_path(report)
    assert_response :success
    assert_match "足場の動画", response.body
    assert_match "動画（見積の公開リンクで再生できます）", response.body
    assert_match "外壁 完成", response.body
  end

  test "index lists reports and the new page searches documents" do
    add_photo
    post photo_reports_path, params: { document_id: @document.id, photo_ids: [ @document.site_photos.last.id ] }

    get photo_reports_path
    assert_response :success
    assert_match ERB::Util.html_escape(@document.title), response.body

    get new_photo_report_path
    assert_response :success
    assert_match "doc-search", response.body

    get search_documents_photo_reports_path, params: { q: @document.title }
    assert_response :success
    results = JSON.parse(response.body)
    hit = results.find { |r| r["root_id"] == @document.id }
    assert hit
    assert_equal true, hit["selectable"]

    get new_photo_report_path, params: { document_id: @document.id }
    assert_response :success
    assert_match "new-report-grid", response.body
  end

  test "search resolves a converted invoice back to its estimate" do
    invoice = @document.convert_to("invoice")
    invoice.update!(title: "変換後の請求書タイトル")

    get search_documents_photo_reports_path, params: { q: "変換後の請求書" }
    results = JSON.parse(response.body)
    hit = results.find { |r| r["number"] == invoice.number }
    assert hit
    assert_equal @document.id, hit["root_id"]
    assert_equal true, hit["selectable"]
  end

  test "destroying a report keeps the photos" do
    photo = add_photo
    post photo_reports_path, params: { document_id: @document.id, photo_ids: [ photo.id ] }
    report = PhotoReport.last

    assert_difference "PhotoReport.count", -1 do
      delete photo_report_path(report)
    end
    assert SitePhoto.exists?(photo.id)
  end

  test "update renames the report to any free text, and a blank title falls back to the dated display" do
    photo = add_photo
    post photo_reports_path, params: { document_id: @document.id, photo_ids: [ photo.id ] }
    report = PhotoReport.last

    patch photo_report_path(report), params: { photo_report: { title: "屋根工事 完了報告 2026-12", layout: "grid" } }
    assert_response :redirect
    assert_equal "屋根工事 完了報告 2026-12", report.reload.title
    assert_equal "屋根工事 完了報告 2026-12", report.display_title

    patch photo_report_path(report), params: { photo_report: { title: "   ", layout: "grid" } }
    assert_response :redirect
    assert_equal "", report.reload.title
    assert_match(/写真報告書（\d{4}\/\d{2}\/\d{2}）/, report.display_title)

    get photo_reports_path
    assert_response :success
    assert_match report.display_title, response.body
    get print_photo_report_path(report)
    assert_response :success
    assert_match report.display_title, response.body
  end
end
