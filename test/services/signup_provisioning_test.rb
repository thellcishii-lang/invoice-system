require "test_helper"

class SignupProvisioningTest < ActiveSupport::TestCase
  include ActionMailer::TestHelper
  include ActiveJob::TestHelper
  test "provisions a tenant with the application's edition" do
    application = SignupApplication.create!(
      company_name: "テスト建設", contact_name: "山田", email: "yamada@example.co.jp",
      agreed_to_terms: true, edition: "construction"
    )
    checkout_session = Struct.new(:customer, :subscription).new("cus_test123", "sub_test123")

    tenant = SignupProvisioning.call(application: application, checkout_session: checkout_session)

    assert tenant.construction?
    assert application.reload.completed?
  end

  test "provisions the tenant with the application's billing interval" do
    application = SignupApplication.create!(
      company_name: "年払い商店", contact_name: "鈴木", email: "suzuki@example.co.jp",
      agreed_to_terms: true, billing_interval: "yearly"
    )
    checkout_session = Struct.new(:customer, :subscription).new("cus_test789", "sub_test789")

    tenant = SignupProvisioning.call(application: application, checkout_session: checkout_session)

    assert tenant.yearly?
  end

  test "enqueues an operator payment-completed notification to both operator addresses" do
    application = SignupApplication.create!(
      company_name: "通知商店", contact_name: "高橋", email: "takahashi@example.co.jp",
      agreed_to_terms: true
    )
    checkout_session = Struct.new(:customer, :subscription, :amount_total)
                             .new("cus_test_notify", "sub_test_notify", 2750)

    assert_enqueued_email_with OperatorNotificationMailer, :payment_completed,
                               args: [ { application_id: application.id, amount_total: 2750 } ] do
      SignupProvisioning.call(application: application, checkout_session: checkout_session)
    end

    perform_enqueued_jobs
    mail = ActionMailer::Base.deliveries.find { |m| m.subject.include?("決済完了・利用開始") }
    assert_equal %w[admin@agent-partners.space everyone.s.ishii@gmail.com dxtaro90@gmail.com], mail.to
    assert_match "通知商店", mail.text_part.body.decoded
    assert_match "2,750円（税込・決済額）", mail.text_part.body.decoded

    # Webhook の再送（発行済み）では通知を重複させない
    assert_enqueued_emails 0 do
      SignupProvisioning.call(application: application.reload, checkout_session: checkout_session)
    end
  end

  test "provisions a general tenant by default" do
    application = SignupApplication.create!(
      company_name: "テスト商店", contact_name: "佐藤", email: "sato@example.co.jp",
      agreed_to_terms: true
    )
    checkout_session = Struct.new(:customer, :subscription).new("cus_test456", "sub_test456")

    tenant = SignupProvisioning.call(application: application, checkout_session: checkout_session)

    assert_equal "general", tenant.edition
  end
end
