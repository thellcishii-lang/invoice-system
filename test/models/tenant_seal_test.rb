require "test_helper"

class TenantSealTest < ActiveSupport::TestCase
  def uploaded_png
    ActionDispatch::Http::UploadedFile.new(
      tempfile: File.new(Rails.root.join("test/fixtures/files/seal.png")),
      filename: "seal.png", type: "image/png"
    )
  end

  test "attach_seal stores a PNG as base64 with its content type" do
    tenant = tenants(:one)

    assert tenant.attach_seal(uploaded_png)
    assert tenant.seal_image?
    assert_equal "image/png", tenant.seal_image_content_type
    assert tenant.seal_image_data_uri.start_with?("data:image/png;base64,")
  end

  test "attach_seal rejects a non-image file" do
    tenant = tenants(:one)
    bad = ActionDispatch::Http::UploadedFile.new(
      tempfile: File.new(Rails.root.join("test/fixtures/files/seal.png")),
      filename: "seal.txt", type: "text/plain"
    )

    assert_not tenant.attach_seal(bad)
    assert_not tenant.seal_image?
    assert tenant.errors[:seal_image].any?
  end

  test "attach_seal shrinks an oversized image automatically" do
    require "vips"
    big = Tempfile.new([ "big-seal", ".png" ])
    Vips::Image.black(2000, 2000).write_to_file(big.path)
    tenant = tenants(:one)
    upload = ActionDispatch::Http::UploadedFile.new(tempfile: big, filename: "big.png", type: "image/png")

    assert tenant.attach_seal(upload)

    png = Base64.decode64(tenant.seal_image_data)
    width, height = png[16, 8].unpack("N2") # PNG IHDR
    assert_operator width, :<=, 400
    assert_operator height, :<=, 400
  rescue LoadError
    skip "libvips is not available in this environment"
  end

  test "attach_seal removes a white background (transparent PNG)" do
    require "vips"
    white = Vips::Image.new_from_array([ [ 255, 255, 255 ] ]).embed(0, 0, 100, 100, extend: :repeat)
    red = Vips::Image.new_from_array([ [ 255, 0, 0 ] ]).embed(0, 0, 40, 40, extend: :repeat)
    file = Tempfile.new([ "seal-white", ".png" ])
    white.insert(red, 30, 30).write_to_file(file.path)
    tenant = tenants(:one)
    upload = ActionDispatch::Http::UploadedFile.new(tempfile: file, filename: "seal.png", type: "image/png")

    assert tenant.attach_seal(upload)
    assert_equal "image/png", tenant.seal_image_content_type

    stored = Vips::Image.new_from_buffer(Base64.decode64(tenant.seal_image_data), "")
    assert_equal 4, stored.bands
    assert_equal 0, stored.getpoint(0, 0)[3], "white corner should be transparent"
    assert_equal 255, stored.getpoint(50, 50)[3], "red mark should stay opaque"
    assert_equal [ 255, 0, 0 ], stored.getpoint(50, 50)[0..2]
  rescue LoadError
    skip "libvips is not available in this environment"
  end

  test "attach_seal converts a JPEG seal to a transparent PNG" do
    require "vips"
    white = Vips::Image.new_from_array([ [ 255, 255, 255 ] ]).embed(0, 0, 100, 100, extend: :repeat)
    red = Vips::Image.new_from_array([ [ 255, 0, 0 ] ]).embed(0, 0, 40, 40, extend: :repeat)
    file = Tempfile.new([ "seal-white", ".jpg" ])
    white.insert(red, 30, 30).write_to_file(file.path)
    tenant = tenants(:one)
    upload = ActionDispatch::Http::UploadedFile.new(tempfile: file, filename: "seal.jpg", type: "image/jpeg")

    assert tenant.attach_seal(upload)
    assert_equal "image/png", tenant.seal_image_content_type

    stored = Vips::Image.new_from_buffer(Base64.decode64(tenant.seal_image_data), "")
    assert_equal 4, stored.bands
    assert_equal 0, stored.getpoint(0, 0)[3], "white corner should be transparent"
    assert_equal 255, stored.getpoint(50, 50)[3], "red mark should stay opaque"
  rescue LoadError
    skip "libvips is not available in this environment"
  end

  test "attach_seal removes a photo-like paper background (luminance ~225)" do
    require "vips"
    paper = Vips::Image.new_from_array([ [ 225, 225, 225 ] ]).embed(0, 0, 100, 100, extend: :repeat)
    red = Vips::Image.new_from_array([ [ 200, 30, 30 ] ]).embed(0, 0, 40, 40, extend: :repeat)
    file = Tempfile.new([ "seal-photo", ".jpg" ])
    paper.insert(red, 30, 30).write_to_file(file.path)
    tenant = tenants(:one)
    upload = ActionDispatch::Http::UploadedFile.new(tempfile: file, filename: "seal.jpg", type: "image/jpeg")

    assert tenant.attach_seal(upload)
    assert_equal "image/png", tenant.seal_image_content_type

    stored = Vips::Image.new_from_buffer(Base64.decode64(tenant.seal_image_data), "")
    assert_equal 4, stored.bands
    assert_equal 0, stored.getpoint(0, 0)[3], "photo paper background should be transparent"
    assert_equal 255, stored.getpoint(50, 50)[3], "red mark should stay opaque"
  rescue LoadError
    skip "libvips is not available in this environment"
  end

  test "remove_seal clears the stored image" do
    tenant = tenants(:one)
    tenant.attach_seal(uploaded_png)

    tenant.remove_seal

    assert_not tenant.reload.seal_image?
    assert_nil tenant.seal_image_data_uri
  end
end
