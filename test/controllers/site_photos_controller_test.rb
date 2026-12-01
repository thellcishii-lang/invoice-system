require "test_helper"

class SitePhotosControllerTest < ActionDispatch::IntegrationTest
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

  test "uploads photos to an estimate and shows the album link and page" do
    assert_difference "@document.site_photos.count", 1 do
      post document_site_photos_path(@document), params: { images: [ png_upload ] }
    end
    assert_redirected_to photos_document_path(@document)
    assert @document.site_photos.last.image.attached?

    get document_path(@document)
    assert_response :success
    assert_match "現場写真", response.body

    get photos_document_path(@document)
    assert_response :success
    assert_match @document.title, response.body
  end

  test "reorder rewrites photo positions in the given order" do
    post document_site_photos_path(@document), params: { images: [ png_upload ] }
    first = @document.site_photos.last
    post document_site_photos_path(@document), params: { images: [ png_upload ] }
    second = @document.site_photos.last

    post reorder_document_site_photos_path(@document), params: { ids: [ second.id, first.id ] }, as: :json
    assert_response :success
    assert_equal [ second.id, first.id ], @document.site_photos.reload.map(&:id)

    post reorder_document_site_photos_path(@document), params: { ids: [ first.id ] }, as: :json
    assert_response :unprocessable_entity
  end

  test "creates a folder, files a photo into it, and edits its comment" do
    post document_site_photo_folders_path(@document), params: { site_photo_folder: { name: "外壁" } }
    folder = @document.site_photo_folders.find_by(name: "外壁")
    assert folder

    post document_site_photos_path(@document), params: { site_photo_folder_id: folder.id, images: [ png_upload ] }
    photo = @document.site_photos.last
    assert_equal folder, photo.site_photo_folder

    patch document_site_photo_path(@document, photo), params: { site_photo: { title: "足場組み立て", comment: "足場を組んだところ", site_photo_folder_id: "" } }
    photo.reload
    assert_equal "足場組み立て", photo.title
    assert_equal "足場を組んだところ", photo.comment
    assert_nil photo.site_photo_folder
  end

  test "deleting a folder moves its photos to unclassified" do
    post document_site_photo_folders_path(@document), params: { site_photo_folder: { name: "屋根" } }
    folder = @document.site_photo_folders.find_by(name: "屋根")
    post document_site_photos_path(@document), params: { site_photo_folder_id: folder.id, images: [ png_upload ] }

    delete document_site_photo_folder_path(@document, folder)
    assert_nil @document.site_photos.last.site_photo_folder
  end

  test "nothing is available while the option is off" do
    @tenant.update!(site_photos_enabled: false)

    get document_path(@document)
    assert_response :success
    assert_no_match "現場写真", response.body

    assert_no_difference "@document.site_photos.count" do
      post document_site_photos_path(@document), params: { images: [ png_upload ] }
    end

    get photos_document_path(@document)
    assert_redirected_to @document

    get sites_path
    assert_redirected_to root_path

    get photo_reports_path
    assert_redirected_to root_path
  end

  test "another tenant cannot touch the photos" do
    post document_site_photos_path(@document), params: { images: [ png_upload ] }
    photo = @document.site_photos.last

    sign_in_as(users(:two))
    delete document_site_photo_path(@document, photo)
    assert_response :not_found
    assert SitePhoto.exists?(photo.id)
  end
end
