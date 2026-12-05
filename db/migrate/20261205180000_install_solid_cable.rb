class InstallSolidCable < ActiveRecord::Migration[8.1]
  def up
    body = File.read(Rails.root.join("db/cable_schema.rb"))
    body = body.sub(/\A.*\bdo\s*\n/, "")
    body = body.sub(/\nend\s*\z/, "\n")
    instance_eval(body)
  end

  def down
    drop_table :solid_cable_messages, if_exists: true
  end
end
