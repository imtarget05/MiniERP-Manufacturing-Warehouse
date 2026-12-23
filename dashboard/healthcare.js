(() => {
  const cfg = window.__MINI_ERP_CONFIG__ || {};
  const API_BASE = (cfg.apiBaseUrl || "").replace(/\/$/, "");
  const TOKEN_KEY = "minierp_hc_token";
  const USER_KEY = "minierp_hc_user";

  const $ = (id) => document.getElementById(id);
  const token = () => sessionStorage.getItem(TOKEN_KEY);
  const toast = (msg, isErr = false) => {
    const el = $("hc-toast");
    if (!el) return;
    el.textContent = msg;
    el.style.color = isErr ? "#b91c1c" : "#0f766e";
  };

  async function api(path, options = {}) {
    const headers = Object.assign({ "Content-Type": "application/json" }, options.headers || {});
    if (token()) headers.Authorization = `Bearer ${token()}`;
    const res = await fetch(`${API_BASE}${path}`, Object.assign({}, options, { headers }));
    const data = await res.json().catch(() => ({}));
    if (!res.ok) {
      const msg = data.message || data.errorCode || `HTTP ${res.status}`;
      throw new Error(msg);
    }
    return data;
  }

  async function checkHealth() {
    try {
      const res = await fetch(`${API_BASE}/api/healthcare/health`);
      const body = await res.json().catch(() => ({}));
      $("hc-api-dot").className = `status-dot ${res.ok ? "ok" : "bad"}`;
      $("hc-api-status").textContent = res.ok ? "SQL Server sẵn sàng" : `Offline (${body.detail || res.status})`;
    } catch {
      $("hc-api-dot").className = "status-dot bad";
      $("hc-api-status").textContent = "Không kết nối được API";
    }
  }

  async function loadAll() {
    await checkHealth();
    if (!token()) return;
    const search = encodeURIComponent($("hc-search")?.value?.trim() || "");
    const lowOnly = $("hc-low-only")?.checked ? "true" : "false";
    const [stock, alerts, recon, logs] = await Promise.all([
      api(`/api/healthcare/stock?search=${search}&lowStockOnly=${lowOnly}`),
      api("/api/healthcare/lots/alerts?days=90"),
      api("/api/healthcare/reconciliation").catch(() => []),
      api("/api/healthcare/audit-logs?page=1&pageSize=30").catch(() => [])
    ]);

    $("hc-kpi-items").textContent = stock.length;
    $("hc-kpi-low").textContent = stock.filter((s) => s.isBelowMinStock).length;
    $("hc-kpi-alerts").textContent = alerts.length;
    $("hc-kpi-recon").textContent = recon.length;

    $("hc-stock-tbody").innerHTML = stock.length
      ? stock.map((i) => `<tr>
          <td>${esc(i.code)}</td><td>${esc(i.name)}</td><td>${esc(i.categoryName)}</td>
          <td>${esc(i.uomCode)}</td><td>${i.eligibleQty}</td><td>${i.totalQtyOnHand}</td>
          <td>${i.minStockLevel}</td><td>${i.isBelowMinStock ? "Thấp" : "Ổn"}</td>
        </tr>`).join("")
      : `<tr><td colspan="8">Không có vật tư phù hợp.</td></tr>`;

    $("hc-lots-tbody").innerHTML = alerts.length
      ? alerts.map((l) => `<tr>
          <td>${l.lotId}</td><td>${esc(l.lotNumber)}</td><td>${esc(l.itemCode)}</td>
          <td>${esc(l.warehouseCode)}</td><td>${esc(String(l.expiryDate).slice(0, 10))}</td>
          <td>${l.daysToExpiry}</td><td>${l.qtyOnHand}</td><td>${esc(l.status)} (${esc(l.expiryBand)})</td>
          <td>${l.status !== "RECALLED" ? `<button class="btn btn-secondary btn-sm" data-recall="${l.lotId}">Thu hồi</button>` : "-"}</td>
        </tr>`).join("")
      : `<tr><td colspan="9">Không có lô cảnh báo.</td></tr>`;

    $("hc-recon-tbody").innerHTML = recon.length
      ? recon.map((r) => `<tr><td>${esc(r.warehouseCode)}</td><td>${esc(r.itemCode)}</td><td>${esc(r.lotNumber)}</td><td>${r.balanceQty}</td><td>${r.ledgerQty}</td><td>${r.discrepancyQty}</td></tr>`).join("")
      : `<tr><td colspan="6">Khớp 100% (không có chênh lệch sổ cái).</td></tr>`;

    $("hc-audit-tbody").innerHTML = logs.length
      ? logs.map((a) => `<tr><td>${esc(String(a.createdAt).slice(0, 19))}</td><td>${esc(a.eventType)}</td><td>${esc(a.entityType)} ${esc(a.entityKey || "")}</td><td>${esc(a.actorUsername)}</td><td>${esc(a.correlationId || "")}</td></tr>`).join("")
      : `<tr><td colspan="5">Chưa có bản ghi kiểm toán (hoặc vai trò không có quyền xem).</td></tr>`;
  }

  function esc(v) {
    return String(v ?? "").replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]));
  }

  function showApp(user) {
    $("hc-login-view").hidden = true;
    $("hc-app").hidden = false;
    $("hc-user-info").textContent = `${user.fullName || user.username} (${(user.roles || []).join(", ")})`;
    loadAll().catch((e) => toast(e.message, true));
  }

  $("hc-login-form").addEventListener("submit", async (e) => {
    e.preventDefault();
    $("hc-login-error").hidden = true;
    try {
      const data = await api("/api/healthcare/auth/login", {
        method: "POST",
        body: JSON.stringify({ username: $("hc-username").value.trim(), password: $("hc-password").value })
      });
      sessionStorage.setItem(TOKEN_KEY, data.accessToken);
      sessionStorage.setItem(USER_KEY, JSON.stringify(data.user));
      showApp(data.user);
    } catch (err) {
      $("hc-login-error").textContent = err.message;
      $("hc-login-error").hidden = false;
    }
  });

  $("hc-logout-btn").addEventListener("click", () => {
    sessionStorage.removeItem(TOKEN_KEY);
    sessionStorage.removeItem(USER_KEY);
    $("hc-app").hidden = true;
    $("hc-login-view").hidden = false;
  });

  $("hc-refresh-btn").addEventListener("click", () => loadAll().catch((e) => toast(e.message, true)));
  $("hc-search-btn").addEventListener("click", () => loadAll().catch((e) => toast(e.message, true)));

  document.querySelectorAll("[data-hc-tab]").forEach((btn) => {
    btn.addEventListener("click", () => {
      document.querySelectorAll("[data-hc-tab]").forEach((b) => b.classList.remove("active"));
      document.querySelectorAll(".tab-pane").forEach((p) => p.classList.remove("active"));
      btn.classList.add("active");
      $(btn.dataset.hcTab).classList.add("active");
      $("hc-breadcrumb").textContent = btn.textContent;
    });
  });

  $("hc-gr-form").addEventListener("submit", async (e) => {
    e.preventDefault();
    try {
      const res = await api("/api/healthcare/goods-receipts", {
        method: "POST",
        body: JSON.stringify({
          warehouseId: Number($("gr-wh").value),
          itemId: Number($("gr-item").value),
          lotNumber: $("gr-lot").value.trim(),
          expiryDate: $("gr-exp").value,
          quantity: Number($("gr-qty").value),
          idempotencyKey: $("gr-key").value.trim() || null
        })
      });
      toast(`Đã nhập kho thành công: ${res.transactionNo} (Lot ID ${res.lotId})`);
      loadAll();
    } catch (err) { toast(`Lỗi nhập kho: ${err.message}`, true); }
  });

  $("hc-issue-form").addEventListener("submit", async (e) => {
    e.preventDefault();
    try {
      const res = await api("/api/healthcare/issues/fefo", {
        method: "POST",
        body: JSON.stringify({
          warehouseId: Number($("is-wh").value),
          itemId: Number($("is-item").value),
          quantity: Number($("is-qty").value),
          allowPartial: $("is-partial").checked,
          idempotencyKey: $("is-key").value.trim() || null
        })
      });
      toast(`Đã xuất kho FEFO: ${res.transactionNo} (${res.issuedQty})`);
      loadAll();
    } catch (err) { toast(`Lỗi xuất kho: ${err.message}`, true); }
  });

  $("hc-tr-form").addEventListener("submit", async (e) => {
    e.preventDefault();
    try {
      const res = await api("/api/healthcare/transfers", {
        method: "POST",
        body: JSON.stringify({
          sourceWarehouseId: Number($("tr-src").value),
          targetWarehouseId: Number($("tr-dst").value),
          itemId: Number($("tr-item").value),
          lotId: Number($("tr-lot").value),
          quantity: Number($("tr-qty").value)
        })
      });
      toast(`Đã chuyển kho: ${res.transactionNo}`);
      loadAll();
    } catch (err) { toast(`Lỗi chuyển kho: ${err.message}`, true); }
  });

  $("hc-lots-tbody").addEventListener("click", async (e) => {
    const lotId = e.target?.dataset?.recall;
    if (!lotId) return;
    const reason = prompt(`Lý do thu hồi lô #${lotId}:`);
    if (!reason) return;
    try {
      await api(`/api/healthcare/lots/${lotId}/recall`, {
        method: "POST",
        body: JSON.stringify({ reason })
      });
      toast(`Đã thu hồi lô #${lotId}`);
      loadAll();
    } catch (err) { toast(`Lỗi thu hồi: ${err.message}`, true); }
  });

  $("hc-adj-form").addEventListener("submit", async (e) => {
    e.preventDefault();
    try {
      const res = await api("/api/healthcare/adjustments", {
        method: "POST",
        body: JSON.stringify({
          warehouseId: Number($("adj-wh").value),
          itemId: Number($("adj-item").value),
          lotId: Number($("adj-lot").value),
          countedQty: Number($("adj-qty").value),
          reason: $("adj-reason").value.trim()
        })
      });
      toast(`Đã tạo phiếu điều chỉnh #${res.adjustmentId} (PENDING)`);
      $("dec-id").value = res.adjustmentId;
    } catch (err) { toast(`Lỗi tạo điều chỉnh: ${err.message}`, true); }
  });

  $("hc-dec-form").addEventListener("submit", async (e) => {
    e.preventDefault();
    const approve = e.submitter?.dataset?.approve === "true";
    try {
      const id = Number($("dec-id").value);
      const res = await api(`/api/healthcare/adjustments/${id}/decision`, {
        method: "POST",
        body: JSON.stringify({ approve })
      });
      toast(`Phiếu #${res.adjustmentId}: ${res.status}`);
      loadAll();
    } catch (err) { toast(`Lỗi phê duyệt: ${err.message}`, true); }
  });

  const savedUser = sessionStorage.getItem(USER_KEY);
  if (token() && savedUser) {
    try { showApp(JSON.parse(savedUser)); } catch { checkHealth(); }
  } else {
    checkHealth();
  }
})();
