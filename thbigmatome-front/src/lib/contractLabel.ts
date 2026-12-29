// 契約の呼び名（チーム編成の表と変更記録の一覧で共通）。
// 2027 の呼び名の選手は 投手契約・野手契約・中継ぎ契約・二刀流契約（通常契約はカードで投手契約か野手契約）、それ以外は今の呼び名。

export type Translate = (key: string) => string

export type ContractCostType =
  | 'normal_cost'
  | 'pitcher_only_cost'
  | 'fielder_only_cost'
  | 'relief_only_cost'
  | 'two_way_cost'

// コスト欄の「通常」の代わりに出す呼び名。種類（pitcher / fielder）が無ければ null
export function normalKindsLabel(t: Translate, kinds: string[] | undefined): string | null {
  if (!kinds?.length) return null
  return [...new Set(kinds)].map((kind) => t('teamMembers.contractNames2027.' + kind)).join('・')
}

// 選手一覧の基本の値（カード専用でない行）の呼び名。値を使うのは、その版に専用の値を持たないカードだけ。
// 返り値: 呼び名の種類 / null（通常の値で保存できないので出さない）/ undefined（呼び名の材料が無いので通常のまま）
export function baseRowKinds(
  kinds: Record<string, string> | undefined,
  unselectableIds: number[] | undefined,
  rows: ReadonlyArray<{
    cost_id: number
    player_card_id?: number | null
    normal_cost: number | null
    relief_only_cost: number | null
    pitcher_only_cost: number | null
    fielder_only_cost: number | null
    two_way_cost: number | null
  }>,
  costId: number,
): string[] | null | undefined {
  const ids = [...Object.keys(kinds ?? {}).map(Number), ...(unselectableIds ?? [])]
  if (!ids.length) return undefined
  const hasOwnValue = (cardId: number) =>
    rows.some(
      (r) =>
        r.cost_id === costId &&
        r.player_card_id === cardId &&
        [
          r.normal_cost,
          r.relief_only_cost,
          r.pitcher_only_cost,
          r.fielder_only_cost,
          r.two_way_cost,
        ].some((value) => value !== null && value !== undefined),
    )
  const names = ids.filter((id) => !hasOwnValue(id)).flatMap((id) => kinds?.[String(id)] ?? [])
  return names.length ? [...new Set(names)] : null
}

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
