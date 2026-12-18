import Foundation

struct Incoming: Equatable {
    let station: String
    let code: String
    let carrier: String
    let original: String
}

struct ParsedBatch {
    var parcels: [Incoming] = []
    var failures: [String] = []
    var hasPickupCandidate = false
}

enum MessageParser {
    private static let carriers = [
        ("中通", "中通快递"), ("圆通", "圆通速递"), ("顺丰", "顺丰速运"), ("京东", "京东快递"),
        ("韵达", "韵达快递"), ("邮政", "中国邮政"), ("EMS", "中国邮政"), ("申通", "申通快递"),
        ("极兔", "极兔速递"), ("德邦", "德邦快递"), ("菜鸟", "菜鸟"), ("丰巢", "丰巢"),
    ]
    private static let token =
        #"(?<![a-z0-9-])(?:[a-z]?\d{1,5}(?:-\d{1,6}){1,3}|[a-z]{1,2}\d{3,8}|\d{4,8})(?![a-z0-9-])"#
    private static let label = #"(?:取件码|提取码|取货码|自提码|开柜码|提货码|取件号|出库码|取件密码|凭借|凭码?|密码)\s*(?:为|是)?\s*[:【“「\[]?\s*"#
    private static let ending = #"(?:驿站|快递柜|自提柜|快递站|代收点|自提点|服务站|智能柜|快递超市|快递点|丰巢柜|丰巢(?!快递柜|智能柜))"#
    private static let place =
        #"(?:已(?:送达|存入|放至|放入|到达|到|放在|存放在|抵达)|请到|请前往|请至|取件地点:?|取件地址:?|位于|存放于|送至|送达|放在|存入|到达|放至|寄存至|至|于|在)\s*【?([^,。!;:【】\n]{0,40}?"#
        + ending + ")"
    private static let simple = #"(?:^|[,。;:\s】])([\p{Han}a-z0-9()·-]{0,24}?"# + ending + ")"
    private static let excluded = "验证码|优惠|折扣|退订|营销|促销|满减|动态密码|动态码|登录|支付密码|支付码|取款|转账|提现|银行卡"
        + "|领取.{0,5}(?:红包|福利|积分|奖励|现金|礼包)|领奖|奖品|礼品|取餐|餐品|外卖|取票|取药|挂号|网盘"
    private static let pickupContext = "取件|取货|快递|包裹|快运|速递|物流|驿站|丰巢|菜鸟|代收点|自提点|智能柜|自提柜|开柜码|自提码|提货码|出库码"

    private static func isPickupCandidate(_ text: String) -> Bool {
        guard text.contains("取"), text.range(of: excluded, options: .regularExpression) == nil else { return false }
        if text.range(of: pickupContext, options: .regularExpression) != nil
            || carriers.contains(where: { text.localizedCaseInsensitiveContains("【" + $0.0 + "】") }) { return true }
        // A bare “凭 … 领取” needs a shelf-style code, not just an arbitrary PIN.
        return text.range(of: #"^(?:请)?凭\s*[a-zA-Z]?\d{1,5}(?:-\d{1,6}){1,3}\s*领取[。.!]?$"#,
                          options: .regularExpression) != nil
    }

    private static func matches(_ pattern: String, in text: String, group: Int = 0) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else { return [] }
        return regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap {
            guard let r = Range($0.range(at: group), in: text) else { return nil }
            return String(text[r])
        }
    }

    static func parse(_ input: String) -> ParsedBatch {
        var batch = ParsedBatch()
        let normalized = input.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .replacingOccurrences(of: #"\n[ \t　]*\n"#, with: "\n\n", options: .regularExpression)
        for part in normalized.components(separatedBy: "\n\n") {
            let original = part.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !original.isEmpty else { continue }
            let text = original.folding(options: .widthInsensitive, locale: nil)
                .replacingOccurrences(of: "[—–－]", with: "-", options: .regularExpression)
            guard isPickupCandidate(text) else {
                batch.failures.append(original)
                continue
            }
            batch.hasPickupCandidate = true
            let sequences = matches(label + "(" + token + #"(?:[、,\s和及与/]+"# + token + ")*)", in: text, group: 1)
            var codes = sequences.flatMap { matches(token, in: $0) }
            if codes.isEmpty {
                codes = matches(token + #"(?=\s*(?:取件|取货|取快递|取包裹|开柜|提货|领取))"#, in: text)
            }
            codes.removeAll { $0.range(of: #"^\d{4}-\d{1,2}-\d{1,2}$"#, options: .regularExpression) != nil }
            guard !codes.isEmpty else {
                batch.failures.append(original)
                continue
            }
            let station =
                (matches(place, in: text, group: 1).first ?? matches(simple, in: text, group: 1).first ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let carrier = carriers.first { text.localizedCaseInsensitiveContains($0.0) }?.1 ?? "未知快递"
            for code in codes {
                batch.parcels.append(
                    Incoming(station: station, code: code.uppercased(), carrier: carrier, original: original))
            }
        }
        return batch
    }
}
