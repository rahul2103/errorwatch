class CreateErrorwatchTables < ActiveRecord::Migration[5.0]
  def change
    create_table :ew_issue do |t|
      t.string :fingerprint, null: false
      t.string :active_slot
      t.string :environment, null: false
      t.string :exception_class
      t.string :status, null: false
      t.datetime :deleted_at
      t.integer :occurrences_count, null: false, default: 0
      t.datetime :first_seen_at
      t.datetime :last_seen_at
      t.timestamps
    end

    add_index :ew_issue, [:fingerprint, :environment, :active_slot], unique: true,
              name: "index_ew_issue_on_active_fingerprint"
    add_index :ew_issue, [:environment, :status]
    add_index :ew_issue, :last_seen_at

    create_table :ew_occurrences do |t|
      t.references :issue, null: false, foreign_key: { to_table: :ew_issue }
      t.string :capture_id, null: false
      t.text :message
      t.text :backtrace
      t.datetime :occurred_at, null: false
      t.string :request_id
      t.string :request_path
      t.string :http_method
      t.string :job_class
      t.text :context
      t.timestamps
    end

    add_index :ew_occurrences, :capture_id, unique: true
    add_index :ew_occurrences, [:issue_id, :occurred_at]
  end
end
