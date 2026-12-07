require "test_helper"

class Operator::TenantsControllerTest < ActionDispatch::IntegrationTest
  setup do
    OperatorAccount.create!(email: "op@example.co.jp", password: "password123")
    @tenant = Tenant.create!(name: "スイッチ商事", billing_status: "active")
  end

  def sign_in_operator
    post operator_session_path, params: { email: "op@example.co.jp", password: "password123" }
  end

  test "operator can switch html mail on and off" do
    sign_in_operator
    assert_not @tenant.html_mail_enabled?

    patch operator_tenant_path(@tenant), params: { tenant: { html_mail_enabled: true } }
    assert_redirected_to operator_root_path
    assert @tenant.reload.html_mail_enabled?

    patch operator_tenant_path(@tenant), params: { tenant: { html_mail_enabled: false } }
    assert_redirected_to operator_root_path
    assert_not @tenant.reload.html_mail_enabled?
  end

  test "operator can switch a tenant between internal and billable" do
    sign_in_operator
    assert_not @tenant.internal?

    patch operator_tenant_path(@tenant), params: { tenant: { internal: true } }
    assert_redirected_to operator_root_path
    assert @tenant.reload.internal?

    patch operator_tenant_path(@tenant), params: { tenant: { internal: false } }
    assert_redirected_to operator_root_path
    assert_not @tenant.reload.internal?
  end

  test "switching requires operator login" do
    patch operator_tenant_path(@tenant), params: { tenant: { html_mail_enabled: true } }

    assert_redirected_to new_operator_session_path
    assert_not @tenant.reload.html_mail_enabled?
  end

  test "operator can create a construction tenant without Stripe" do
    sign_in_operator

    assert_difference -> { Tenant.count }, 1 do
      assert_difference -> { User.count }, 1 do
        assert_difference -> { ActionMailer::Base.deliveries.size }, 1 do
          post operator_tenants_path, params: {
            tenant: { name: "山田工務店", email: "info@yamada-koumuten.example",
                      edition: "construction", billing_interval: "monthly" },
            contact_name: "山田 太郎"
          }
        end
      end
    end

    assert_redirected_to operator_root_path
    tenant = Tenant.order(:created_at).last
    assert tenant.construction?
    assert tenant.billing_active?
    assert tenant.internal?
    assert_nil tenant.stripe_customer_id
    assert_nil tenant.stripe_subscription_id
    assert_equal "info@yamada-koumuten.example", tenant.users.first.email_address
    assert_equal [ "info@yamada-koumuten.example" ], ActionMailer::Base.deliveries.last.to
  end

  test "duplicate email re-renders the form without creating a tenant" do
    existing = Tenant.create!(name: "既存商事", billing_status: "active")
    existing.users.create!(name: "既存 花子", email_address: "dup@example.co.jp", password: "password123")
    sign_in_operator

    assert_no_difference -> { Tenant.count } do
      post operator_tenants_path, params: {
        tenant: { name: "新規商事", email: "dup@example.co.jp",
                  edition: "general", billing_interval: "monthly" },
        contact_name: "新規 太郎"
      }
    end

    assert_response :unprocessable_entity
  end

  test "creation requires operator login" do
    assert_no_difference -> { Tenant.count } do
      post operator_tenants_path, params: {
        tenant: { name: "不正商事", email: "bad@example.co.jp",
                  edition: "general", billing_interval: "monthly" },
        contact_name: "不正 太郎"
      }
    end

    assert_redirected_to new_operator_session_path
  end

  test "new form requires operator login" do
    get new_operator_tenant_path

    assert_redirected_to new_operator_session_path
  end
end
