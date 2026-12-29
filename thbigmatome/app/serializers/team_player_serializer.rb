class TeamPlayerSerializer < PlayerSerializer
  attributes :selected_cost_type, :current_cost, :cost_list_id, :excluded_from_team_total, :display_name,
             :player_card_id

  def rule_set
    @instance_options[:rule_set] || RuleSet.for_year(nil)
  end

  def membership
    # membership_views: 時点の契約を反映した TeamMembership（player_id => view）。無ければ今の行（写し）
    @membership ||= begin
      found = @instance_options[:membership_views]&.fetch(object.id, nil) || membership_row
      # 所属の行の選手を、まとめて読み込み済みの object にする（別の実体だと 1 人ごとに読み直す）
      found.tap { |tm| tm&.association(:player)&.target = object }
    end
  end

  # 所属の行。controller が読み込み済みならその中から引く（1 人ごとに問い合わせない）
  def membership_row
    memberships = object.team_memberships
    team_id = @instance_options[:team].id
    memberships.loaded? ? memberships.find { |tm| tm.team_id == team_id } : memberships.find_by(team_id: team_id)
  end
  private :membership_row

  def selected_cost_type
    membership.selected_cost_type
  end

  # 行ごとのコスト表の版（controller が時点で決めて渡す。{ player_id => Cost }）。無ければ nil
  def cost_list
    @instance_options[:cost_lists]&.fetch(object.id, nil)
  end

  def cost_list_id
    cost_list&.id
  end

  def current_cost
    return nil unless cost_list

    membership.selected_cost_value(cost_list)
  end

  def excluded_from_team_total
    membership.excluded_from_team_total
  end

  def display_name
    membership.display_name
  end

  def player_card_id
    membership.player_card_id
  end

  # 時点のルール（RuleSet。コントローラが渡す。無ければ legacy）で選べる契約。通常契約を選べない時点は、二刀流の 2 枚持ちから通常を外す
  attribute :available_cost_types do
    object.available_cost_types_at(rule_set, membership.player_card)
  end

  # 2027 の呼び名（投手契約・野手契約・中継ぎ契約・二刀流契約）で表すか。false なら今の呼び名のまま
  attribute :contract_named_2027 do
    membership.contract_named_2027?(rule_set)
  end

  # 通常契約（normal_cost）をなんと呼ぶか（pitcher / fielder / normal）。2027 の呼び名の時だけ pitcher か fielder になる
  attribute :normal_contract_kind do
    probe = TeamMembership.new(player: object, player_card: membership.player_card, selected_cost_type: "normal_cost")
    probe.contract_named_2027?(rule_set) ? probe.contract_kind(rule_set).to_s : "normal"
  end

  # 選んだ契約の種類（pitcher / fielder / relief / two_way / normal）
  attribute :contract_kind do
    membership.contract_kind(rule_set).to_s
  end

  attribute :player_card_info do
    pc = membership.player_card
    next nil unless pc

    {
      id: pc.id,
      card_type: pc.card_type,
      card_set_name: pc.card_set.name,
      card_set_id: pc.card_set_id,
      variant: pc.variant,
      version_label: pc.version_label
    }
  end
end
