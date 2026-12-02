import Foundation

extension MedalRepository {
    /// 勋章里的乐迷信息（艺人名等），走 `detail` 的同一份缓存。
    func fan(url: String, medalId: String, encUin: String) async throws -> FanMedal? {
        let detail = try await self.detail(url, medalId: medalId, encUin: encUin)
        return detail.fan
    }
}
