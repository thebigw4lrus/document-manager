# Development QA accounts. Each wallet gets the same movements, so any member
# can upload every file in test_data. Running db:seed again does not add a
# second copy of a movement. The test database stays empty: CI replants seeds.
return unless Rails.env.development?

Qa.write_files!(Rails.root.join("test_data"))

Qa::MEMBERS.each do |email|
  balance = Qa.prepare_member!(email)
  formatted = Money.from_cents(balance[:amount_cents], balance[:currency]).format
  puts "Seeded #{email} / #{Qa::PASSWORD} (#{Qa::FREELANCER_NAME}). Wallet #{formatted}."
end
