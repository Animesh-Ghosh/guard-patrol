# This file is auto-generated from the current state of the database. Instead
# of editing this file, please use the migrations feature of Active Record to
# incrementally modify your database, and then regenerate this schema definition.
#
# This file is the source Rails uses to define your schema when running `bin/rails
# db:schema:load`. When creating a new database, `bin/rails db:schema:load` tends to
# be faster and is potentially less error prone than running all of your
# migrations from scratch. Old migrations may fail to apply correctly if those
# migrations use external dependencies or application code.
#
# It's strongly recommended that you check this file into your version control system.

ActiveRecord::Schema[8.1].define(version: 2026_12_17_000000) do
  create_table "guards", force: :cascade do |t|
    t.string "slug", null: false
    t.string "name", null: false
    t.string "beat_name", null: false
    t.string "color", null: false
    t.index ["slug"], name: "index_guards_on_slug", unique: true
  end

  create_table "positions", force: :cascade do |t|
    t.integer "guard_id", null: false
    t.datetime "observed_at", null: false
    t.float "latitude", null: false
    t.float "longitude", null: false
    t.index ["guard_id", "observed_at"], name: "index_positions_on_guard_id_and_observed_at", unique: true
    t.index ["observed_at"], name: "index_positions_on_observed_at"
    t.check_constraint "latitude BETWEEN -90 AND 90", name: "valid_latitude"
    t.check_constraint "longitude BETWEEN -180 AND 180", name: "valid_longitude"
  end

  add_foreign_key "positions", "guards"
end
