// 契約の呼び名（チーム編成の表と変更記録の一覧で共通）。
// 2027 の呼び名の選手は 投手契約・野手契約・中継ぎ契約・二刀流契約（通常契約はカードで投手契約か野手契約）、それ以外は今の呼び名。

export type Translate = (key: string) => string

export type ContractCostType =
  | 'normal_cost'
  | 'pitcher_only_cost'
  | 'fielder_only_cost'
  | 'relief_only_cost'
  | 'two_way_cost'

export function contractLabel(
  t: Translate,
  named2027: boolean | undefined,
  normalContractKind: string | null | undefined,
  type: ContractCostType,
): string {
  if (!named2027) return t('teamMembers.costTypes.' + type)

  const kind = {
    normal_cost: normalContractKind ?? 'normal',
    relief_only_cost: 'relief',
    pitcher_only_cost: 'pitcher',
    fielder_only_cost: 'fielder',
    two_way_cost: 'two_way',
  }[type]
  return t('teamMembers.contractNames2027.' + kind)
}
