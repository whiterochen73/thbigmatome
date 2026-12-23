require "rails_helper"
require Rails.root.join("script/ci_rspec_shard").to_s

# Test Basis: cmd_3024 (CI の RSpec を組に分ける。全 spec がちょうど 1 回走ることを CI が確かめる)
RSpec.describe CiRspecShard do
  let(:root) { Dir.mktmpdir }

  after { FileUtils.remove_entry(root) }

  def write_spec(name, body = "RSpec.describe('x') { it { expect(1).to eq(1) } }\n")
    path = File.join(root, "spec", name)
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, body)
  end

  def all_shards(total)
    Array.new(total) { |index| described_class.shard_files(root, index, total) }
  end

  describe "組分け" do
    before { 7.times { |i| write_spec("models/m#{i}_spec.rb", "#" * (i + 1) * 10) } }

    it "全ファイルがどれか 1 つの組にちょうど 1 回入る" do
      expect(all_shards(3).flatten.sort).to eq(described_class.spec_files(root))
    end

    it "spec を足しても減らしても、ちょうど 1 回ずつのまま" do
      write_spec("requests/deep/added_spec.rb")
      File.delete(File.join(root, "spec/models/m0_spec.rb"))

      expect(all_shards(3).flatten.sort).to eq(described_class.spec_files(root))
      expect(all_shards(3).flatten).to include("spec/requests/deep/added_spec.rb")
    end

    it "ディレクトリの symlink の中の spec も、ちょうど 1 回入る" do
      FileUtils.mkdir_p(File.join(root, "elsewhere"))
      File.write(File.join(root, "elsewhere/linked_spec.rb"), "")
      File.symlink("../elsewhere", File.join(root, "spec/linked"))

      expect(all_shards(3).flatten.count("spec/linked/linked_spec.rb")).to eq(1)
      expect(all_shards(3).flatten).to eq(all_shards(3).flatten.uniq)
    end

    it "組が 1 つなら全ファイルが入る" do
      expect(all_shards(1)).to eq([ described_class.spec_files(root) ])
    end

    it "何度作っても同じで、渡す順にも依らない" do
      weights = { "a" => 5, "b" => 5, "c" => 3, "d" => 2 }

      expect(described_class.split(weights, 2)).to eq([ %w[a c], %w[b d] ])
      expect(described_class.split(weights.to_a.reverse.to_h, 2)).to eq([ %w[a c], %w[b d] ])
    end

    it "HEAVY にあるファイルは、大きさでなくその重みで分ける" do
      write_spec("lib/tasks/import_card_reread_a_spec.rb", "#")

      expect(all_shards(2)).to include([ "spec/lib/tasks/import_card_reread_a_spec.rb" ])
    end

    it "ファイルが組の数より少なければ落とす" do
      expect { described_class.shard_files(root, 0, 8) }.to raise_error(described_class::Error, /0 本の組/)
    end

    it "範囲外の INDEX は落とす" do
      expect { described_class.shard_files(root, 3, 3) }.to raise_error(described_class::Error)
      expect { described_class.shard_files(root, -1, 3) }.to raise_error(described_class::Error)
    end
  end

  describe "抜けと重なりの検出" do
    let(:files) { %w[a b c] }

    it "抜け・重なり・一覧に無いファイル・空の一覧で落ちる" do
      [ [ %w[a], %w[b] ], [ %w[a b], %w[b c] ], [ %w[a b], %w[c d] ] ].each do |shards|
        expect { described_class.verify!(files, shards) }.to raise_error(described_class::Error)
      end
      expect { described_class.verify!([], [ [] ]) }.to raise_error(described_class::Error, /1 本もない/)
    end

    it "組分けが壊れたら 0 以外で終わり、rspec を起こさない" do
      write_spec("a_spec.rb")
      write_spec("b_spec.rb")
      allow(described_class).to receive(:split).and_return([ %w[spec/a_spec.rb] ])
      allow(described_class).to receive(:run)

      expect { expect(described_class.main(%w[0 1], root: root)).to eq(1) }.to output(/抜け/).to_stderr
      expect(described_class).not_to have_received(:run)
    end

    it "spec が 1 本も無い・引数がおかしい時は 0 以外で終わる" do
      [ %w[0 1], %w[0], %w[x 2] ].each do |argv|
        expect { expect(described_class.main(argv, root: root)).to eq(1) }.to output(/ci_rspec_shard/).to_stderr
      end
    end
  end

  describe "rspec の実行" do
    def run_shard
      described_class.main(%w[0 1], root: root)
    end

    it "通れば 0 で終わる" do
      write_spec("a_spec.rb")

      expect { expect(run_shard).to eq(0) }.to output(/1 files, 1 examples/).to_stdout_from_any_process
    end

    it "失敗する example があれば 0 以外で終わる" do
      write_spec("a_spec.rb", "RSpec.describe('x') { it { expect(1).to eq(2) } }\n")

      expect { expect(run_shard).to eq(1) }.to output(/rspec が失敗した/).to_stderr_from_any_process
        .and output(/1 failure/).to_stdout_from_any_process
    end

    it "0 examples は成功にしない" do
      write_spec("a_spec.rb", "RSpec.describe('x') { }\n")

      expect { expect(run_shard).to eq(1) }.to output(/1 件も走っていない/).to_stderr_from_any_process
        .and output(/0 examples/).to_stdout_from_any_process
    end
  end
end
