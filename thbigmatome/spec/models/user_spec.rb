require 'rails_helper'

RSpec.describe User, type: :model do
  describe 'バリデーション' do
    describe 'has_secure_password' do
      it 'パスワードなしでは作成できない' do
        user = build(:user, password: nil)
        expect(user).not_to be_valid
        expect(user.errors[:password]).to be_present
      end

      it 'パスワードが設定されていれば有効' do
        user = build(:user, password: 'password123')
        expect(user).to be_valid
      end

      it 'authenticateメソッドが使える' do
        user = create(:user, password: 'password123')
        expect(user.authenticate('password123')).to eq(user)
        expect(user.authenticate('wrong_password')).to be false
      end
    end

    describe 'パスワードの長さ（cmd_2025）' do
      it '7 文字は作成できない' do
        user = build(:user, password: 'abc1234')
        expect(user).not_to be_valid
        expect(user.errors[:password]).to be_present
      end

      it '8 文字は作成できる' do
        expect(build(:user, password: 'abc12345')).to be_valid
      end

      it '変更でも 8 文字未満は通らず、元のパスワードのまま' do
        user = create(:user, password: 'password123')
        expect(user.update(password: 'short12')).to be false
        expect(user.reload.authenticate('password123')).to eq(user)
      end

      it '変更で 8 文字以上なら通る' do
        user = create(:user, password: 'password123')
        expect(user.update(password: 'newpass789')).to be true
        expect(user.reload.authenticate('newpass789')).to eq(user)
      end

      context '8 文字未満のパスワードを持つ既存ユーザー' do
        let!(:legacy) do
          u = create(:user, password: 'password123')
          u.update_columns(password_digest: BCrypt::Password.create('abc', cost: 4))
          u.reload
        end

        it 'ログインの照合ができる' do
          expect(legacy.authenticate('abc')).to eq(legacy)
        end

        it 'パスワード以外の項目は更新できる' do
          expect(legacy.update(display_name: '改名')).to be true
        end

        it 'ロールの更新もできる' do
          expect(legacy.update(role: :commissioner)).to be true
        end
      end

      it 'パスワードを変えずに保存し直せる' do
        user = User.find(create(:user).id)
        expect(user.update(display_name: '別名')).to be true
      end
    end

    describe 'name' do
      it { is_expected.to validate_presence_of(:name) }
      it { is_expected.to validate_uniqueness_of(:name) }

      it '同じnameのユーザーは作成できない' do
        create(:user, name: 'duplicate_name')
        duplicate = build(:user, name: 'duplicate_name')
        expect(duplicate).not_to be_valid
        expect(duplicate.errors[:name]).to be_present
      end

      it 'nilはエラー' do
        user = build(:user, name: nil)
        expect(user).not_to be_valid
        expect(user.errors[:name]).to be_present
      end

      it '空文字はエラー' do
        user = build(:user, name: '')
        expect(user).not_to be_valid
        expect(user.errors[:name]).to be_present
      end
    end

    describe 'display_name' do
      it { is_expected.to validate_presence_of(:display_name) }

      it 'nilはエラー' do
        user = build(:user, display_name: nil)
        expect(user).not_to be_valid
        expect(user.errors[:display_name]).to be_present
      end

      it '空文字はエラー' do
        user = build(:user, display_name: '')
        expect(user).not_to be_valid
        expect(user.errors[:display_name]).to be_present
      end
    end
  end

  describe 'enum' do
    it { is_expected.to define_enum_for(:role).with_values(player: 0, commissioner: 1) }

    it 'デフォルトはplayer' do
      user = User.new
      expect(user.role).to eq('player')
    end

    it 'commissionerに設定できる' do
      user = create(:user, :commissioner)
      expect(user).to be_commissioner
    end

    it 'playerに設定できる' do
      user = create(:user)
      expect(user).to be_player
    end
  end

  describe 'ファクトリ' do
    it 'デフォルトファクトリが有効' do
      expect(build(:user)).to be_valid
    end

    it 'commissionerトレイトが有効' do
      expect(build(:user, :commissioner)).to be_valid
    end
  end
end
