# 読み込み: a source material (書き出し) stored against a document — a photo
# of handwritten notes, a PDF, a text file. Whatever an AI reads to build a
# draft is saved here first, so the material stays in the system (not in a
# chat) and every draft remains traceable to its source.
class DocumentSource < ApplicationRecord
  belongs_to :tenant
  belongs_to :document

  has_one_attached :file

  validate :file_must_be_attached

  before_validation :fill_filename

  private

  def fill_filename
    self.filename = file.filename.to_s if filename.blank? && file.attached?
  end

  def file_must_be_attached
    errors.add(:file, :blank) unless file.attached?
  end
end
