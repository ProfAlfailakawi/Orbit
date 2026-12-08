import SwiftUI

struct OrbitMacDashboard: View {
    @ObservedObject var model: OrbitMacModel
    @State private var query = ""
    private let ink = Color(red: 0.06, green: 0.09, blue: 0.20)
    private let violet = Color(red: 0.25, green: 0.27, blue: 0.88)
    private let mist = Color(red: 0.94, green: 0.95, blue: 0.99)

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 25) {
                header
                if let data = model.data {
                    if model.page == .orbit {
                        summary(data)
                        statusStrip(data)
                        programSection(data, compact: true)
                    } else {
                        programSection(data, compact: false)
                    }
                } else {
                    signedOut
                }
            }
            .frame(maxWidth: 1100, alignment: .leading)
            .padding(.horizontal, 36).padding(.vertical, 34)
            .frame(maxWidth: .infinity)
        }
        .background(mist)
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Circle().fill(violet).frame(width: 7, height: 7)
                    Text("مركز القيادة").font(.caption.weight(.semibold)).foregroundStyle(violet)
                }
                Text(model.page == .orbit ? "نبض أنظمتك، من مكان واحد" : "كل البرامج في نطاق رؤيتك")
                    .font(.system(size: 32, weight: .bold, design: .rounded)).foregroundStyle(ink)
                Text(model.page == .orbit ? "حالة واضحة وتفاصيل تستحق انتباهك، دون تشتيت." : "ابحث في البرامج وتابع آخر حالة منشورة لكل واحد منها.")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer(minLength: 12)
            Image(systemName: "circle.hexagongrid.fill")
                .font(.system(size: 34)).foregroundStyle(violet)
                .frame(width: 72, height: 72)
                .background(.white.opacity(0.85), in: RoundedRectangle(cornerRadius: 20))
                .accessibilityHidden(true)
        }
    }

    private var signedOut: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack(spacing: 17) {
                Image(systemName: "lock.shield")
                    .font(.system(size: 28)).foregroundStyle(violet)
                    .frame(width: 64, height: 64)
                    .background(violet.opacity(0.09), in: RoundedRectangle(cornerRadius: 18))
                VStack(alignment: .leading, spacing: 5) {
                    Text("مساحة مراقبة خاصة").font(.title2.bold()).foregroundStyle(ink)
                    Text(model.loading ? "نتصل بأوربت ونجهز بياناتك…" : "افتح الموقع داخل التطبيق لتسجيل الدخول أو الدخول إلى العرض التجريبي.")
                        .foregroundStyle(.secondary)
                }
            }
            Button(action: model.openWebsite) {
                Label("فتح أوربت", systemImage: "arrow.up.left")
                    .font(.headline).frame(minWidth: 145)
            }
            .buttonStyle(.borderedProminent).controlSize(.large).tint(violet)
            #if DEBUG
            Text(model.diagnostic).font(.caption2).textSelection(.enabled)
            #endif
        }
        .padding(30)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.white, in: RoundedRectangle(cornerRadius: 25))
        .overlay(RoundedRectangle(cornerRadius: 25).stroke(violet.opacity(0.08)))
    }

    private func summary(_ data: OData) -> some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(alignment: .top, spacing: 16) {
                VStack(alignment: .leading, spacing: 9) {
                    Text(data.demo ? "وضع العرض التجريبي" : "الملخص المباشر")
                        .font(.caption.weight(.semibold)).foregroundStyle(.white.opacity(0.73))
                    Text(data.summary.headline.isEmpty ? "جاري قراءة الحالة" : data.summary.headline)
                        .font(.system(size: 27, weight: .bold, design: .rounded))
                        .fixedSize(horizontal: false, vertical: true)
                    if let reason = data.summary.reason, !reason.isEmpty {
                        Text(reason).font(.subheadline).foregroundStyle(.white.opacity(0.82))
                    }
                }
                Spacer(minLength: 12)
                Image(systemName: data.summary.tone == "bad" ? "exclamationmark.triangle.fill" : data.summary.tone == "warn" ? "exclamationmark.circle.fill" : "checkmark.shield.fill")
                    .font(.system(size: 31)).foregroundStyle(.white)
            }
            HStack(spacing: 12) {
                metric("البرامج", value: data.rows.count, symbol: "square.grid.2x2")
                metric("تحتاج تدخلاً", value: data.summary.bad, symbol: "exclamationmark.triangle")
                metric("تحتاج متابعة", value: data.summary.warn, symbol: "eye")
            }
        }
        .foregroundStyle(.white)
        .padding(27)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(LinearGradient(colors: [ink, Color(red: 0.16, green: 0.19, blue: 0.49), violet], startPoint: .topTrailing, endPoint: .bottomLeading), in: RoundedRectangle(cornerRadius: 26))
    }

    private func metric(_ title: String, value: Int, symbol: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).font(.headline)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: String(value)).font(.title3.bold()).environment(\.layoutDirection, .leftToRight)
                Text(title).font(.caption).foregroundStyle(.white.opacity(0.73))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(.white.opacity(0.11), in: RoundedRectangle(cornerRadius: 14))
    }

    private func statusStrip(_ data: OData) -> some View {
        HStack(spacing: 12) {
            Image(systemName: data.online ? "wifi" : "wifi.slash")
                .foregroundStyle(data.online ? .green : .orange)
            Text(data.online ? "الاتصال متاح" : "الاتصال غير متاح")
            if data.syncing { ProgressView().controlSize(.small) }
            if let stamp = data.lastCheckAt {
                Spacer()
                Text("آخر فحص: \(Date(timeIntervalSince1970: stamp / 1000).formatted(date: .abbreviated, time: .shortened))")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .font(.subheadline.weight(.medium))
        .padding(.horizontal, 18).padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.white, in: RoundedRectangle(cornerRadius: 16))
    }

    private func programSection(_ data: OData, compact: Bool) -> some View {
        let sorted = data.rows.sorted { $0.tone.rank == $1.tone.rank ? $0.name.localizedStandardCompare($1.name) == .orderedAscending : $0.tone.rank < $1.tone.rank }
        let filtered = sorted.filter { query.isEmpty || $0.name.localizedStandardContains(query) || $0.text.localizedStandardContains(query) }
        return VStack(alignment: .leading, spacing: 15) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(compact ? "برامجك" : "قائمة البرامج").font(.title2.bold()).foregroundStyle(ink)
                    Text("ترتيب حسب أولوية المتابعة").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if compact {
                    Button("عرض الكل") { model.select(.programs) }.buttonStyle(.link)
                }
            }
            if !compact {
                TextField("ابحث باسم البرنامج أو حالته", text: $query)
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: 430)
            }
            if filtered.isEmpty {
                ContentUnavailableView(query.isEmpty ? "لا توجد برامج بعد" : "لا توجد نتائج", systemImage: "magnifyingglass", description: Text(query.isEmpty ? "ستظهر البرامج هنا بعد إضافتها في أوربت." : "جرّب كلمة بحث أخرى."))
            } else {
                LazyVStack(spacing: 10) {
                    ForEach(compact ? Array(filtered.prefix(6)) : filtered) { row in
                        rowCard(row)
                    }
                }
            }
        }
    }

    private func rowCard(_ row: ORow) -> some View {
        let color: Color = row.tone == .bad ? .red : row.tone == .warn ? .orange : row.tone == .ok ? .green : .gray
        return HStack(spacing: 15) {
            Image(systemName: row.tone == .bad ? "exclamationmark.triangle.fill" : row.tone == .warn ? "exclamationmark.circle.fill" : row.tone == .ok ? "checkmark.circle.fill" : "square.dashed")
                .font(.title3).foregroundStyle(color)
                .frame(width: 45, height: 45)
                .background(color.opacity(0.10), in: RoundedRectangle(cornerRadius: 12))
            VStack(alignment: .leading, spacing: 4) {
                Text(row.name).font(.headline).foregroundStyle(ink)
                Text(row.text).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer(minLength: 8)
            if row.incidents > 0 {
                Text(verbatim: String(row.incidents))
                    .font(.caption.bold()).foregroundStyle(color)
                    .padding(.horizontal, 9).padding(.vertical, 5)
                    .background(color.opacity(0.10), in: Capsule())
                    .accessibilityLabel("\(row.incidents) حوادث")
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.white, in: RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(color.opacity(0.13)))
    }
}
