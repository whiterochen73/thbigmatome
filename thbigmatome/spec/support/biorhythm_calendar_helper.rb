# 暦の表（db/import/biorhythm/biorhythm_calendars.csv の実物）をテスト DB へ入れる（cmd_2020）。
module BiorhythmCalendarHelper
  def load_biorhythm_calendars
    BiorhythmCalendarImporter.call(apply: true)
  end

  def d2016(m, d) = Date.new(2016, m, d)
  def d2026(m, d) = Date.new(2026, m, d)
end

RSpec.configure { |c| c.include BiorhythmCalendarHelper }
