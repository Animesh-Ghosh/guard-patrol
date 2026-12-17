class CreatePatrolHistory < ActiveRecord::Migration[8.1]
  def change
    create_table :guards do |table|
      table.string :slug, null: false
      table.string :name, null: false
      table.string :beat_name, null: false
      table.string :color, null: false
      table.index :slug, unique: true
    end

    create_table :positions do |table|
      table.references :guard, null: false, foreign_key: true, index: false
      table.datetime :observed_at, null: false
      table.float :latitude, null: false
      table.float :longitude, null: false
      table.index [:guard_id, :observed_at], unique: true
      table.index :observed_at
      table.check_constraint "latitude BETWEEN -90 AND 90", name: "valid_latitude"
      table.check_constraint "longitude BETWEEN -180 AND 180", name: "valid_longitude"
    end
  end
end
