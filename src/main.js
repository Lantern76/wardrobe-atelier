import './styles.css';
import Chart from 'chart.js/auto';
import {
  ArrowUpDown,
  BarChart3,
  Briefcase,
  Camera,
  Check,
  CheckCircle2,
  Columns2,
  Copy,
  createIcons,
  Download,
  ExternalLink,
  FileSpreadsheet,
  Folder,
  FolderOpen,
  Footprints,
  HardDrive,
  Heart,
  Layers,
  LayoutGrid,
  List,
  Package,
  PackageCheck,
  Pencil,
  Plus,
  PlusCircle,
  Receipt,
  Ruler,
  Search,
  SearchX,
  Shield,
  Shirt,
  Shuffle,
  Sparkles,
  Tag,
  Trash2,
  Truck,
  Watch,
  X,
} from 'lucide';
import {
  CARE_TASKS_BY_CATEGORY,
  DEMO_ITEMS,
  DEMO_OUTFITS,
  DEMO_SIZES,
} from './demo-data.js';
import {
  exportFile,
  getVaultLocationLabel,
  isTauriDesktop,
  launchExternalUrl,
  loadWardrobeData,
  pickAndReadImportFile,
  revealVaultInFinder,
  saveWardrobeData,
} from './storage.js';

const APP_ICONS = {
  ArrowUpDown,
  BarChart3,
  Briefcase,
  Camera,
  Check,
  CheckCircle2,
  Columns2,
  Copy,
  Download,
  ExternalLink,
  FileSpreadsheet,
  Folder,
  FolderOpen,
  Footprints,
  HardDrive,
  Heart,
  Layers,
  LayoutGrid,
  List,
  Package,
  PackageCheck,
  Pencil,
  Plus,
  PlusCircle,
  Receipt,
  Ruler,
  Search,
  SearchX,
  Shield,
  Shirt,
  Shuffle,
  Sparkles,
  Tag,
  Trash2,
  Truck,
  Watch,
  X,
};

function refreshIcons() {
  createIcons({ icons: APP_ICONS });
}

function getTodayLabel() {
  return new Date().toLocaleDateString('en-US', {
    month: 'short',
    day: 'numeric',
    year: 'numeric',
  });
}

const state = {
  items: [],
  sizes: [],
  outfits: [],
  activeTab: 'closet',
  viewMode: 'grid',
  categoryFilter: 'All',
  statusFilter: 'All',
  seasonFilter: 'All',
  favoritesOnly: false,
  searchQuery: '',
  sortBy: 'status',
};

let categoryChart = null;
let statusChart = null;
let seasonChart = null;
let pendingModalImage = null;
let quickUploadTargetId = null;
let activeDetailItemId = null;
let saveQueuePromise = Promise.resolve();

function clone(obj) {
  return JSON.parse(JSON.stringify(obj));
}

function inferSwatchHex(colorStr, category) {
  const c = (colorStr || '').toLowerCase();
  if (c.includes('navy') || c.includes('blue')) return '#1F3352';
  if (c.includes('charcoal') || c.includes('slate') || c.includes('black')) return '#34363A';
  if (c.includes('gray') || c.includes('grey')) return '#7E8287';
  if (c.includes('tan') || c.includes('camel') || c.includes('oak') || c.includes('chestnut')) return '#8C5832';
  if (c.includes('brown') || c.includes('espresso') || c.includes('grain') || c.includes('leather')) return '#4E311F';
  if (c.includes('olive') || c.includes('green')) return '#3E523F';
  if (c.includes('burgundy') || c.includes('oxblood')) return '#5E232B';
  return category === 'Footwear' ? '#523A28' : '#2C3E50';
}

function hydrateItem(item) {
  const cat = String(item.category || 'Shirts');
  const col = String(item.color || '');
  return {
    id: item.id || `item-${Date.now()}-${Math.random().toString(36).slice(2, 6)}`,
    name: String(item.name || 'Untitled Piece'),
    brand: String(item.brand || 'Unbranded'),
    category: cat,
    size: String(item.size || ''),
    color: col,
    swatchHex: item.swatchHex || inferSwatchHex(col, cat),
    status: ['Owned', 'In Transit', 'Watchlist'].includes(item.status) ? item.status : 'Owned',
    season: String(item.season || 'All-Season'),
    price: item.price !== null && item.price !== undefined && item.price !== '' && !Number.isNaN(Number(item.price))
      ? Number(item.price)
      : null,
    retailPrice: item.retailPrice !== null && item.retailPrice !== undefined && item.retailPrice !== '' && !Number.isNaN(Number(item.retailPrice))
      ? Number(item.retailPrice)
      : null,
    shippingCost: item.shippingCost !== null && item.shippingCost !== undefined && item.shippingCost !== '' && !Number.isNaN(Number(item.shippingCost))
      ? Number(item.shippingCost)
      : null,
    dutyUsd: item.dutyUsd !== null && item.dutyUsd !== undefined && item.dutyUsd !== '' && !Number.isNaN(Number(item.dutyUsd))
      ? Number(item.dutyUsd)
      : null,
    currency: ['USD', 'GBP', 'EUR'].includes(item.currency) ? item.currency : 'USD',
    wears: Number(item.wears || 0),
    lastWorn: item.lastWorn || null,
    favorite: Boolean(item.favorite),
    orderRef: item.orderRef ? String(item.orderRef) : '',
    orderDate: item.orderDate ? String(item.orderDate) : '',
    carrier: item.carrier ? String(item.carrier) : '',
    tracking: item.tracking ? String(item.tracking) : '',
    trackingUrl: item.trackingUrl ? String(item.trackingUrl) : '',
    notes: item.notes ? String(item.notes) : '',
    careChecks: Array.isArray(item.careChecks) ? item.careChecks : [],
    image: item.image || null,
  };
}

function persistState() {
  const snapshot = {
    version: 2,
    updatedAt: new Date().toISOString(),
    items: state.items,
    sizes: state.sizes,
    outfits: state.outfits,
  };
  saveQueuePromise = saveQueuePromise
    .then(() => saveWardrobeData(snapshot))
    .catch((err) => {
      console.error('Failed to persist wardrobe data:', err);
      showToast('Warning: Could not write to local storage vault');
    });
}

function showToast(message, undoCallback) {
  const container = document.getElementById('toast-container');
  if (!container) return;
  const el = document.createElement('div');
  el.className = 'toast-enter pointer-events-auto px-4 py-2.5 rounded-xl bg-[#1C1917] text-white text-xs sm:text-sm shadow-lg flex items-center gap-3';
  const span = document.createElement('span');
  span.textContent = message;
  el.appendChild(span);

  if (typeof undoCallback === 'function') {
    const undoBtn = document.createElement('button');
    undoBtn.type = 'button';
    undoBtn.className = 'px-2 py-0.5 rounded bg-[#9A5B25] hover:bg-[#B26A2D] text-white text-xs font-semibold transition';
    undoBtn.textContent = 'Undo';
    undoBtn.addEventListener('click', () => {
      undoCallback();
      el.remove();
    });
    el.appendChild(undoBtn);
  }

  container.appendChild(el);
  setTimeout(() => {
    if (!el.parentNode) return;
    el.style.opacity = '0';
    el.style.transition = 'opacity 0.2s ease';
    setTimeout(() => el.remove(), 220);
  }, undoCallback ? 4800 : 2600);
}

function formatMoney(amount, currency) {
  if (amount === null || amount === undefined || Number.isNaN(Number(amount))) return '—';
  const num = Number(amount);
  const sym = currency === 'GBP' ? '£' : currency === 'EUR' ? '€' : '$';
  return sym + num.toLocaleString('en-US', { minimumFractionDigits: 2, maximumFractionDigits: 2 });
}

function formatMultiCurrencyMap(totalsByCurrency, emptyFallback = '$0.00') {
  const parts = [];
  if (totalsByCurrency.USD > 0) parts.push(formatMoney(totalsByCurrency.USD, 'USD'));
  if (totalsByCurrency.GBP > 0) parts.push(formatMoney(totalsByCurrency.GBP, 'GBP'));
  if (totalsByCurrency.EUR > 0) parts.push(formatMoney(totalsByCurrency.EUR, 'EUR'));
  return parts.length > 0 ? parts.join(' + ') : emptyFallback;
}

function approxUsdValue(item) {
  if (item.price === null || item.price === undefined || Number.isNaN(Number(item.price))) return -1;
  const p = Number(item.price);
  if (item.currency === 'GBP') return p * 1.27;
  if (item.currency === 'EUR') return p * 1.08;
  return p;
}

function escapeHtml(str) {
  if (str === null || str === undefined) return '';
  return String(str)
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;')
    .replace(/'/g, '&#39;');
}

function statusBadgeClass(status) {
  if (status === 'In Transit') return 'bg-[#9A5B25]/12 text-[#9A5B25] border border-[#9A5B25]/25';
  if (status === 'Owned') return 'bg-emerald-700/10 text-emerald-800 border border-emerald-700/20';
  return 'bg-[#1E3A5F]/10 text-[#1E3A5F] border border-[#1E3A5F]/20';
}

function categoryIcon(category) {
  const map = {
    Trousers: 'columns-2',
    Shirts: 'shirt',
    Footwear: 'footprints',
    Outerwear: 'shield',
    Knitwear: 'sparkles',
    Tailoring: 'briefcase',
    Accessories: 'watch',
  };
  return map[category] || 'tag';
}

function inferCarrierTrackingUrl(carrier, tracking, explicitUrl) {
  if (explicitUrl && /^https?:\/\//i.test(explicitUrl)) return explicitUrl;
  if (!tracking || tracking === '—' || /^DEMO/i.test(tracking)) return null;
  const c = (carrier || '').toLowerCase();
  const code = encodeURIComponent(tracking.trim());
  if (c.includes('ups')) return `https://www.ups.com/track?tracknum=${code}`;
  if (c.includes('dhl')) return `https://www.dhl.com/us-en/home/tracking/tracking-express.html?submit=1&tracking-id=${code}`;
  if (c.includes('fedex')) return `https://www.fedex.com/fedextrack/?trknbr=${code}`;
  if (c.includes('usps')) return `https://tools.usps.com/go/TrackConfirmAction?tLabels=${code}`;
  if (c.includes('royal mail')) return `https://www.royalmail.com/track-your-item#/tracking-results/${code}`;
  return null;
}

function compressImageFile(file, callback) {
  if (!file) return;
  const reader = new FileReader();
  reader.onload = (ev) => {
    const img = new Image();
    img.onload = () => {
      const maxDim = 1200;
      let w = img.width;
      let h = img.height;
      if (w > maxDim || h > maxDim) {
        if (w >= h) {
          h = Math.round((h * maxDim) / w);
          w = maxDim;
        } else {
          w = Math.round((w * maxDim) / h);
          h = maxDim;
        }
      }
      const canvas = document.createElement('canvas');
      canvas.width = w;
      canvas.height = h;
      const ctx = canvas.getContext('2d');
      ctx.drawImage(img, 0, 0, w, h);
      const dataUrl = canvas.toDataURL('image/jpeg', 0.85);
      callback(dataUrl);
    };
    img.src = ev.target.result;
  };
  reader.readAsDataURL(file);
}

function computeFinancialSummary(items) {
  const spend = { USD: 0, GBP: 0, EUR: 0 };
  const savings = { USD: 0, GBP: 0, EUR: 0 };
  const shippingAndDuty = { USD: 0, GBP: 0, EUR: 0 };

  items.forEach((item) => {
    if (item.status === 'Watchlist') return;
    const cur = ['USD', 'GBP', 'EUR'].includes(item.currency) ? item.currency : 'USD';
    if (item.price !== null && item.price !== undefined && !Number.isNaN(Number(item.price))) {
      const p = Number(item.price);
      spend[cur] += p;
      if (item.retailPrice && Number(item.retailPrice) > p) {
        savings[cur] += Number(item.retailPrice) - p;
      }
    }
    if (item.shippingCost && !Number.isNaN(Number(item.shippingCost))) {
      const sc = Number(item.shippingCost);
      spend[cur] += sc;
      shippingAndDuty[cur] += sc;
    }
    if (item.dutyUsd && !Number.isNaN(Number(item.dutyUsd))) {
      const d = Number(item.dutyUsd);
      spend.USD += d;
      shippingAndDuty.USD += d;
    }
  });

  return { spend, savings, shippingAndDuty };
}

function updateKPIs() {
  const total = state.items.length;
  const transitItems = state.items.filter((i) => i.status === 'In Transit');
  const inTransit = transitItems.length;
  const owned = state.items.filter((i) => i.status === 'Owned').length;
  const watchlist = state.items.filter((i) => i.status === 'Watchlist').length;
  const totalWears = state.items.reduce((acc, i) => acc + (Number(i.wears) || 0), 0);

  const { spend, savings } = computeFinancialSummary(state.items);

  document.getElementById('kpi-total').textContent = String(total);
  document.getElementById('kpi-total-sub').textContent = `${owned} owned · ${inTransit} incoming · ${watchlist} watch`;
  document.getElementById('kpi-transit').textContent = String(inTransit);

  const activeCarriers = [...new Set(transitItems.map((i) => i.carrier).filter(Boolean))];
  document.getElementById('kpi-transit-sub').textContent = inTransit > 0
    ? (activeCarriers.length > 0 ? activeCarriers.join(' · ') : `${inTransit} incoming piece${inTransit === 1 ? '' : 's'}`)
    : (total > 0 ? 'All orders delivered' : 'No active shipments');

  document.getElementById('kpi-owned').textContent = String(owned);
  document.getElementById('kpi-owned-sub').textContent = `Ready to wear · ${totalWears} wear${totalWears === 1 ? '' : 's'}`;
  document.getElementById('nav-transit-badge').textContent = String(inTransit);

  document.getElementById('kpi-spend').textContent = formatMultiCurrencyMap(spend, '$0.00');
  const savingsStr = formatMultiCurrencyMap(savings, '');
  document.getElementById('kpi-spend-sub').textContent = savingsStr
    ? `${savingsStr} saved off retail`
    : 'Includes shipping & duties';
}

function renderCategoryPills() {
  const container = document.getElementById('category-pills');
  const counts = { All: state.items.length };
  state.items.forEach((item) => {
    counts[item.category] = (counts[item.category] || 0) + 1;
  });
  const categories = ['All', ...Object.keys(counts).filter((k) => k !== 'All').sort()];

  container.innerHTML = categories.map((cat) => {
    const isActive = state.categoryFilter === cat;
    return `<button type="button" data-cat="${escapeHtml(cat)}" class="pill-btn ${isActive ? 'active' : 'bg-[#FAF9F6] text-[#57534E] border-[#DFD9CE] hover:bg-[#EFECE5]'} px-3 py-1.5 rounded-full text-xs font-medium border">
      ${escapeHtml(cat)} <span class="opacity-75 ml-0.5">(${counts[cat]})</span>
    </button>`;
  }).join('');
}

function getFilteredItems() {
  const q = state.searchQuery.trim().toLowerCase();
  const statusOrder = { 'In Transit': 0, Owned: 1, Watchlist: 2 };

  return state.items
    .filter((item) => {
      if (state.categoryFilter !== 'All' && item.category !== state.categoryFilter) return false;
      if (state.statusFilter !== 'All' && item.status !== state.statusFilter) return false;
      if (state.seasonFilter !== 'All' && item.season !== state.seasonFilter) return false;
      if (state.favoritesOnly && !item.favorite) return false;
      if (q) {
        const hay = [item.name, item.brand, item.category, item.size, item.color, item.orderRef, item.tracking, item.notes]
          .filter(Boolean).join(' ').toLowerCase();
        if (!hay.includes(q)) return false;
      }
      return true;
    })
    .sort((a, b) => {
      if (state.sortBy === 'name') return a.name.localeCompare(b.name);
      if (state.sortBy === 'brand') return a.brand.localeCompare(b.brand);
      if (state.sortBy === 'wears') return (b.wears || 0) - (a.wears || 0);
      if (state.sortBy === 'price-desc') return approxUsdValue(b) - approxUsdValue(a);
      const sDiff = (statusOrder[a.status] ?? 9) - (statusOrder[b.status] ?? 9);
      if (sDiff !== 0) return sDiff;
      const imgDiff = (b.image ? 1 : 0) - (a.image ? 1 : 0);
      return imgDiff !== 0 ? imgDiff : a.name.localeCompare(b.name);
    });
}

function renderClosetGrid() {
  const onboarding = document.getElementById('onboarding-state');
  const toolbar = document.getElementById('closet-toolbar');
  const resultsBar = document.getElementById('results-bar');
  const grid = document.getElementById('items-grid');
  const tableWrap = document.getElementById('items-table-wrap');
  const tableBody = document.getElementById('items-table-tbody');
  const empty = document.getElementById('empty-state');
  const countEl = document.getElementById('results-count');
  const clearBtn = document.getElementById('btn-clear-filters');

  if (state.items.length === 0) {
    onboarding.classList.remove('hidden');
    toolbar.classList.add('hidden');
    resultsBar.classList.add('hidden');
    grid.innerHTML = '';
    tableBody.innerHTML = '';
    grid.classList.add('hidden');
    tableWrap.classList.add('hidden');
    empty.classList.add('hidden');
    return;
  }

  onboarding.classList.add('hidden');
  toolbar.classList.remove('hidden');
  resultsBar.classList.remove('hidden');

  const filtered = getFilteredItems();
  const hasFilters = state.categoryFilter !== 'All'
    || state.statusFilter !== 'All'
    || state.seasonFilter !== 'All'
    || state.favoritesOnly
    || state.searchQuery.trim() !== '';
  clearBtn.classList.toggle('hidden', !hasFilters);
  countEl.textContent = `Showing ${filtered.length} of ${state.items.length} pieces`;

  if (filtered.length === 0) {
    grid.innerHTML = '';
    tableBody.innerHTML = '';
    grid.classList.add('hidden');
    tableWrap.classList.add('hidden');
    empty.classList.remove('hidden');
    return;
  }
  empty.classList.add('hidden');

  const isTable = state.viewMode === 'table';
  grid.classList.toggle('hidden', isTable);
  tableWrap.classList.toggle('hidden', !isTable);

  if (isTable) {
    tableBody.innerHTML = filtered.map((item) => {
      const priceLabel = item.price !== null && item.price !== undefined
        ? formatMoney(item.price, item.currency)
        : '—';
      const wears = Number(item.wears || 0);
      return `
        <tr class="hover:bg-[#FAF9F6] transition">
          <td class="py-3 px-4">
            <button type="button" data-action="detail" data-id="${escapeHtml(item.id)}" class="text-left group">
              <p class="font-semibold text-[#1C1917] group-hover:text-[#9A5B25] transition">${escapeHtml(item.name)}</p>
              <p class="text-xs text-[#57534E]">${escapeHtml(item.brand)}${item.color ? ` · ${escapeHtml(item.color)}` : ''}</p>
            </button>
          </td>
          <td class="py-3 px-4 text-xs text-[#57534E]">${escapeHtml(item.category)}</td>
          <td class="py-3 px-4 text-xs font-medium text-[#1C1917]">${escapeHtml(item.size || '—')}</td>
          <td class="py-3 px-4 text-xs text-[#57534E]">${escapeHtml(item.season || 'All-Season')}</td>
          <td class="py-3 px-4">
            <span class="px-2 py-0.5 rounded-full text-[11px] font-medium ${statusBadgeClass(item.status)}">${escapeHtml(item.status)}</span>
          </td>
          <td class="py-3 px-4 text-right font-medium text-[#1C1917]">${escapeHtml(priceLabel)}</td>
          <td class="py-3 px-4">
            <div class="flex items-center justify-center gap-1.5">
              <button type="button" data-action="unwear" data-id="${escapeHtml(item.id)}" aria-label="Decrease wears" class="w-6 h-6 rounded border border-[#DFD9CE] bg-white text-[#57534E] hover:bg-[#EFECE5] flex items-center justify-center text-xs" ${wears === 0 ? 'disabled' : ''}>−</button>
              <span class="w-6 text-center text-xs font-semibold text-[#1C1917]">${wears}</span>
              <button type="button" data-action="wear" data-id="${escapeHtml(item.id)}" aria-label="Increase wears" class="w-6 h-6 rounded bg-[#1C1917] text-white hover:bg-[#292524] flex items-center justify-center text-xs">+</button>
            </div>
          </td>
          <td class="py-3 px-4 text-right">
            <div class="inline-flex items-center gap-1">
              <button type="button" data-action="detail" data-id="${escapeHtml(item.id)}" aria-label="Care and details" class="p-1.5 rounded-lg text-[#57534E] hover:bg-[#EFECE5] hover:text-[#1C1917]">
                <i data-lucide="sparkles" class="w-3.5 h-3.5"></i>
              </button>
              <button type="button" data-action="edit" data-id="${escapeHtml(item.id)}" aria-label="Edit item" class="p-1.5 rounded-lg text-[#57534E] hover:bg-[#EFECE5] hover:text-[#1C1917]">
                <i data-lucide="pencil" class="w-3.5 h-3.5"></i>
              </button>
              <button type="button" data-action="delete" data-id="${escapeHtml(item.id)}" aria-label="Delete item" class="p-1.5 rounded-lg text-[#57534E] hover:bg-red-50 hover:text-red-700">
                <i data-lucide="trash-2" class="w-3.5 h-3.5"></i>
              </button>
            </div>
          </td>
        </tr>
      `;
    }).join('');
    return;
  }

  grid.innerHTML = filtered.map((item) => {
    const priceLabel = item.price !== null && item.price !== undefined
      ? formatMoney(item.price, item.currency) + (item.dutyUsd ? ` (+$${Number(item.dutyUsd).toFixed(2)} duty)` : '')
      : 'Owned piece';
    const wears = Number(item.wears || 0);
    const cpw = (item.price && wears > 0)
      ? `${formatMoney(Number(item.price) / wears, item.currency)}/wear`
      : null;
    const swatch = item.swatchHex || inferSwatchHex(item.color, item.category);
    const careDone = Array.isArray(item.careChecks) ? item.careChecks.length : 0;

    const mediaBlock = item.image
      ? `<div class="relative aspect-[4/3] w-full overflow-hidden rounded-t-[0.8rem] bg-[#EFECE5] group">
           <img src="${item.image}" alt="${escapeHtml(item.name)}" data-action="detail" data-id="${escapeHtml(item.id)}" class="w-full h-full object-cover cursor-pointer group-hover:scale-[1.02] transition duration-300" />
           <span class="absolute top-3 left-3 px-2.5 py-0.5 rounded-full text-[11px] font-semibold backdrop-blur-sm bg-white/90 text-[#1C1917] shadow-sm">${escapeHtml(item.category)}</span>
           <button type="button" data-action="fav" data-id="${escapeHtml(item.id)}" aria-label="Toggle favorite" class="absolute top-3 right-3 w-8 h-8 rounded-full bg-white/90 backdrop-blur-sm flex items-center justify-center shadow-sm hover:bg-white transition">
             <i data-lucide="heart" class="w-4 h-4 ${item.favorite ? 'fill-[#9A5B25] text-[#9A5B25]' : 'text-[#57534E]'}"></i>
           </button>
           ${item.retailPrice && item.price !== null && Number(item.retailPrice) > Number(item.price)
             ? `<span class="absolute bottom-3 left-3 px-2 py-0.5 rounded-md text-[11px] font-semibold bg-emerald-900/85 text-white backdrop-blur-sm">Saved ${formatMoney(Number(item.retailPrice) - Number(item.price), item.currency)}</span>`
             : ''}
         </div>`
      : `<div class="relative aspect-[4/3] w-full overflow-hidden rounded-t-[0.8rem] bg-gradient-to-br from-[#F3EFE6] via-[#EAE4D7] to-[#DFD7C7] atelier-weave flex flex-col items-center justify-center p-4 border-b border-[#E7E2D8]">
           <span class="absolute top-3 left-3 px-2.5 py-0.5 rounded-full text-[11px] font-semibold bg-white/90 text-[#1C1917] shadow-sm">${escapeHtml(item.category)}</span>
           <button type="button" data-action="fav" data-id="${escapeHtml(item.id)}" aria-label="Toggle favorite" class="absolute top-3 right-3 w-8 h-8 rounded-full bg-white/90 flex items-center justify-center shadow-sm hover:bg-white transition">
             <i data-lucide="heart" class="w-4 h-4 ${item.favorite ? 'fill-[#9A5B25] text-[#9A5B25]' : 'text-[#57534E]'}"></i>
           </button>
           <div data-action="detail" data-id="${escapeHtml(item.id)}" class="cursor-pointer flex flex-col items-center text-center">
             <div class="w-16 h-16 rounded-2xl shadow-md flex items-center justify-center text-white mb-2.5 border-2 border-white/80" style="background-color: ${escapeHtml(swatch)}">
               <i data-lucide="${categoryIcon(item.category)}" class="w-7 h-7"></i>
             </div>
             <span class="text-xs font-semibold text-[#1C1917]">${escapeHtml(item.color || item.brand)}</span>
             <span class="text-[11px] text-[#57534E] mt-0.5">Size ${escapeHtml(item.size || 'Standard')}</span>
           </div>
           <button type="button" data-action="upload-photo" data-id="${escapeHtml(item.id)}" class="absolute bottom-3 right-3 inline-flex items-center gap-1 px-2.5 py-1 rounded-lg text-[11px] font-medium bg-white/90 hover:bg-white text-[#1C1917] shadow-sm border border-[#E7E2D8] transition">
             <i data-lucide="camera" class="w-3 h-3 text-[#9A5B25]"></i>
             <span>Add Photo</span>
           </button>
         </div>`;

    return `
      <article class="card-surface item-card flex flex-col justify-between">
        <div>
          ${mediaBlock}
          <div class="p-4 space-y-2.5">
            <div class="flex items-start justify-between gap-2">
              <div class="min-w-0">
                <p class="text-[11px] font-semibold uppercase tracking-wider text-[#9A5B25] truncate">${escapeHtml(item.brand)}</p>
                <button type="button" data-action="detail" data-id="${escapeHtml(item.id)}" class="text-left text-sm sm:text-base font-semibold text-[#1C1917] hover:text-[#9A5B25] leading-snug transition">
                  ${escapeHtml(item.name)}
                </button>
              </div>
              <span class="shrink-0 px-2 py-0.5 rounded-full text-[11px] font-medium ${statusBadgeClass(item.status)}">${escapeHtml(item.status)}</span>
            </div>

            <div class="flex flex-wrap gap-1.5 text-xs text-[#57534E]">
              ${item.size ? `<span class="px-2 py-0.5 rounded-md bg-[#FAF9F6] border border-[#E7E2D8]">Size: <strong class="text-[#1C1917] font-medium">${escapeHtml(item.size)}</strong></span>` : ''}
              ${item.color ? `<span class="inline-flex items-center gap-1.5 px-2 py-0.5 rounded-md bg-[#FAF9F6] border border-[#E7E2D8]"><span class="w-2.5 h-2.5 rounded-full border border-black/10" style="background-color:${escapeHtml(swatch)}"></span>${escapeHtml(item.color)}</span>` : ''}
              ${item.season ? `<span class="px-2 py-0.5 rounded-md bg-[#FAF9F6] border border-[#E7E2D8]">${escapeHtml(item.season)}</span>` : ''}
            </div>

            <div class="flex items-center justify-between text-xs pt-0.5">
              <span class="font-semibold text-[#1C1917]">${escapeHtml(priceLabel)}</span>
              <span class="text-[#57534E]">${wears} wear${wears === 1 ? '' : 's'}${cpw ? ` · ${escapeHtml(cpw)}` : ''}</span>
            </div>

            ${item.lastWorn ? `<p class="text-[11px] text-emerald-800 font-medium">Last worn: ${escapeHtml(item.lastWorn)}</p>` : ''}
            ${item.notes ? `<p class="text-xs text-[#57534E] leading-relaxed line-clamp-2">${escapeHtml(item.notes)}</p>` : ''}
          </div>
        </div>

        <div class="px-4 py-3 border-t border-[#F2EFE9] bg-[#FAF9F6]/60 rounded-b-[0.8rem] flex items-center justify-between gap-2">
          <div class="flex items-center gap-1.5">
            ${item.status === 'In Transit'
              ? `<button type="button" data-action="deliver" data-id="${escapeHtml(item.id)}" class="inline-flex items-center gap-1 px-2.5 py-1.5 text-xs font-medium bg-emerald-700 text-white rounded-lg hover:bg-emerald-800 transition">
                   <i data-lucide="package-check" class="w-3.5 h-3.5"></i>
                   <span>Delivered</span>
                 </button>`
              : item.status === 'Watchlist'
              ? `<button type="button" data-action="deliver" data-id="${escapeHtml(item.id)}" class="inline-flex items-center gap-1 px-2.5 py-1.5 text-xs font-medium bg-[#1E3A5F] text-white rounded-lg hover:bg-[#162C49] transition">
                   <i data-lucide="plus-circle" class="w-3.5 h-3.5"></i>
                   <span>Move to Closet</span>
                 </button>`
              : `<div class="inline-flex items-center gap-1">
                   ${wears > 0
                     ? `<button type="button" data-action="unwear" data-id="${escapeHtml(item.id)}" aria-label="Remove 1 wear" class="px-2 py-1.5 text-xs font-semibold bg-white border border-[#DFD9CE] text-[#57534E] rounded-lg hover:bg-[#EFECE5] transition">−</button>`
                     : ''}
                   <button type="button" data-action="wear" data-id="${escapeHtml(item.id)}" class="inline-flex items-center gap-1 px-2.5 py-1.5 text-xs font-medium bg-[#1C1917] text-white rounded-lg hover:bg-[#292524] transition">
                     <i data-lucide="plus" class="w-3.5 h-3.5"></i>
                     <span>Log Wear</span>
                   </button>
                 </div>`}
          </div>
          <div class="flex items-center gap-1">
            <button type="button" data-action="detail" data-id="${escapeHtml(item.id)}" title="Care &amp; Details" aria-label="Care and details" class="inline-flex items-center gap-1 px-2 py-1.5 rounded-lg text-xs font-medium text-[#57534E] hover:bg-[#EFECE5] hover:text-[#1C1917] transition">
              <i data-lucide="sparkles" class="w-3.5 h-3.5 text-[#9A5B25]"></i>
              ${careDone > 0 ? `<span>${careDone}</span>` : ''}
            </button>
            <button type="button" data-action="edit" data-id="${escapeHtml(item.id)}" aria-label="Edit item" class="p-1.5 rounded-lg text-[#57534E] hover:bg-[#EFECE5] hover:text-[#1C1917] transition">
              <i data-lucide="pencil" class="w-3.5 h-3.5"></i>
            </button>
            <button type="button" data-action="delete" data-id="${escapeHtml(item.id)}" aria-label="Delete item" class="p-1.5 rounded-lg text-[#57534E] hover:bg-red-50 hover:text-red-700 transition">
              <i data-lucide="trash-2" class="w-3.5 h-3.5"></i>
            </button>
          </div>
        </div>
      </article>
    `;
  }).join('');
}

function renderShipments() {
  const container = document.getElementById('shipments-container');
  const shipmentItems = state.items.filter((i) => Boolean(i.orderRef) || i.status === 'In Transit');

  if (shipmentItems.length === 0) {
    container.innerHTML = `
      <div class="card-surface p-8 text-center col-span-full space-y-3">
        <div class="w-12 h-12 mx-auto rounded-full bg-[#EFECE5] text-[#9A5B25] flex items-center justify-center">
          <i data-lucide="package" class="w-6 h-6"></i>
        </div>
        <div class="space-y-1">
          <h3 class="text-base font-semibold text-[#1C1917]">No incoming shipments or tracked orders yet</h3>
          <p class="text-xs sm:text-sm text-[#57534E] max-w-md mx-auto">
            Add an item with status <strong>In Transit</strong> (or attach an Order Reference &amp; Carrier Tracking number) to track deliveries here.
          </p>
        </div>
        <button type="button" data-action="add-incoming-empty" class="inline-flex items-center gap-1.5 px-4 py-2 text-xs sm:text-sm font-medium bg-[#9A5B25] text-white rounded-lg hover:bg-[#824B1D] transition">
          <i data-lucide="plus" class="w-4 h-4"></i>
          <span>Add Incoming Order</span>
        </button>
      </div>
    `;
    return;
  }

  // Group items dynamically by orderRef (or fallback key for unreferenced incoming items)
  const groups = new Map();
  shipmentItems.forEach((item) => {
    const key = item.orderRef && item.orderRef.trim() !== '' ? item.orderRef.trim() : '__UNGROUPED_INCOMING__';
    if (!groups.has(key)) groups.set(key, []);
    groups.get(key).push(item);
  });

  const cards = [];
  groups.forEach((items, key) => {
    const isUngrouped = key === '__UNGROUPED_INCOMING__';
    const orderRef = isUngrouped ? 'Incoming Parcel' : key;
    const brands = [...new Set(items.map((i) => i.brand).filter(Boolean))];
    const merchant = brands.join(', ') || 'Wardrobe Order';
    const carrier = items.map((i) => i.carrier).find(Boolean) || 'Carrier';
    const tracking = items.map((i) => i.tracking).find(Boolean) || '—';
    const explicitUrl = items.map((i) => i.trackingUrl).find(Boolean) || '';
    const trackingUrl = inferCarrierTrackingUrl(carrier, tracking, explicitUrl);
    const rawDate = items.map((i) => i.orderDate).find(Boolean) || '';
    let ordered = '—';
    if (rawDate) {
      const parsed = new Date(`${rawDate}T00:00:00`);
      ordered = !Number.isNaN(parsed.getTime())
        ? parsed.toLocaleDateString('en-US', { month: 'short', day: 'numeric', year: 'numeric' })
        : rawDate;
    }

    const delivered = items.every((i) => i.status === 'Owned');
    const inTransitCount = items.filter((i) => i.status === 'In Transit').length;
    const statusLabel = delivered
      ? 'Delivered to Closet'
      : `${inTransitCount} piece${inTransitCount === 1 ? '' : 's'} In Transit`;
    const progress = delivered ? 100 : (tracking !== '—' ? 72 : 48);

    const { spend, savings, shippingAndDuty } = computeFinancialSummary(items);
    const summaryParts = [];
    const totalPaid = formatMultiCurrencyMap(spend, '');
    if (totalPaid) summaryParts.push(`Landed total: ${totalPaid}`);
    const savedStr = formatMultiCurrencyMap(savings, '');
    if (savedStr) summaryParts.push(`Saved ${savedStr} off retail`);
    const dutyStr = formatMultiCurrencyMap(shippingAndDuty, '');
    if (dutyStr) summaryParts.push(`Includes ${dutyStr} shipping/duties`);

    cards.push({
      groupKey: key,
      orderRef,
      merchant,
      carrier,
      tracking,
      trackingUrl,
      ordered,
      statusLabel,
      progress,
      delivered,
      summary: summaryParts.join(' · ') || 'Tracked in your local wardrobe ledger',
      items,
    });
  });

  // Sort active shipments before delivered ones
  cards.sort((a, b) => Number(a.delivered) - Number(b.delivered));

  container.innerHTML = cards.map((s) => `
    <div class="card-surface p-5 flex flex-col justify-between space-y-4">
      <div class="space-y-3">
        <div class="flex items-start justify-between gap-2">
          <div>
            <span class="text-xs font-semibold uppercase tracking-wider text-[#9A5B25]">${escapeHtml(s.carrier)} · ${escapeHtml(s.orderRef)}</span>
            <h3 class="text-base font-semibold text-[#1C1917] mt-0.5">${escapeHtml(s.merchant)}</h3>
          </div>
          <span class="px-2.5 py-1 rounded-full text-xs font-medium ${s.delivered ? 'bg-emerald-700/10 text-emerald-800' : 'bg-[#9A5B25]/12 text-[#9A5B25]'}">
            ${s.delivered ? 'Delivered' : 'In Transit'}
          </span>
        </div>

        <div class="p-3 rounded-xl bg-[#FAF9F6] border border-[#E7E2D8] text-xs space-y-1.5">
          <div class="flex justify-between items-center gap-2">
            <span class="text-[#57534E]">Tracking #</span>
            ${s.trackingUrl
              ? `<button type="button" data-action="open-track-url" data-url="${escapeHtml(s.trackingUrl)}" class="font-mono font-medium text-[#1E3A5F] hover:underline inline-flex items-center gap-1">
                   <span>${escapeHtml(s.tracking)}</span>
                   <i data-lucide="external-link" class="w-3 h-3"></i>
                 </button>`
              : `<span class="font-mono font-medium text-[#1C1917]">${escapeHtml(s.tracking)}</span>`}
          </div>
          <div class="flex justify-between gap-2">
            <span class="text-[#57534E]">Order Date</span>
            <span class="text-[#1C1917]">${escapeHtml(s.ordered)}</span>
          </div>
          <div class="flex justify-between gap-2">
            <span class="text-[#57534E]">Status</span>
            <span class="text-[#1C1917] font-medium text-right">${escapeHtml(s.statusLabel)}</span>
          </div>
        </div>

        <div>
          <div class="flex justify-between text-[11px] text-[#57534E] mb-1">
            <span>Ordered</span>
            <span>Shipped</span>
            <span>Customs / Hub</span>
            <span>Delivered</span>
          </div>
          <div class="w-full h-2 rounded-full bg-[#EFECE5] overflow-hidden">
            <div class="h-full rounded-full transition-all duration-300 ${s.delivered ? 'bg-emerald-700' : 'bg-[#9A5B25]'}" style="width: ${s.progress}%"></div>
          </div>
        </div>

        <div class="space-y-1.5 pt-1">
          <p class="text-xs font-semibold text-[#1C1917]">Items (${s.items.length})</p>
          ${s.items.map((it) => `
            <div class="flex items-center justify-between text-xs py-1.5 border-b border-[#F2EFE9] last:border-0">
              <div class="flex items-center gap-2 min-w-0">
                ${it.image
                  ? `<img src="${it.image}" alt="" class="w-8 h-8 rounded object-cover shrink-0 border border-[#E7E2D8]" />`
                  : `<span class="w-3 h-3 rounded-full shrink-0" style="background-color:${escapeHtml(it.swatchHex || '#1E3A5F')}"></span>`}
                <div class="truncate">
                  <span class="font-medium text-[#1C1917]">${escapeHtml(it.name)}</span>
                  ${it.size ? `<span class="text-[#57534E]"> · ${escapeHtml(it.size)}</span>` : ''}
                </div>
              </div>
              <span class="font-medium text-[#1C1917] shrink-0 ml-2">${formatMoney(it.price, it.currency)}</span>
            </div>
          `).join('')}
        </div>
        <p class="text-xs text-[#57534E]">${escapeHtml(s.summary)}</p>
      </div>

      <div class="pt-2 border-t border-[#EFECE5] flex flex-wrap items-center justify-between gap-2">
        <div class="flex items-center gap-1.5">
          ${s.tracking !== '—'
            ? `<button type="button" data-action="copy-track" data-track="${escapeHtml(s.tracking)}" class="inline-flex items-center gap-1.5 px-3 py-1.5 text-xs font-medium bg-[#FAF9F6] border border-[#DFD9CE] text-[#1C1917] rounded-lg hover:bg-[#EFECE5] transition">
                 <i data-lucide="copy" class="w-3.5 h-3.5"></i>
                 <span>Copy Tracking</span>
               </button>`
            : ''}
          ${s.trackingUrl
            ? `<button type="button" data-action="open-track-url" data-url="${escapeHtml(s.trackingUrl)}" class="inline-flex items-center gap-1 px-3 py-1.5 text-xs font-medium bg-[#FAF9F6] border border-[#DFD9CE] text-[#1E3A5F] rounded-lg hover:bg-[#EFECE5] transition">
                 <span>Track Carrier</span>
                 <i data-lucide="external-link" class="w-3 h-3"></i>
               </button>`
            : ''}
        </div>
        ${!s.delivered
          ? `<button type="button" data-action="deliver-order" data-group="${escapeHtml(s.groupKey)}" class="inline-flex items-center gap-1.5 px-3.5 py-1.5 text-xs font-medium bg-emerald-700 text-white rounded-lg hover:bg-emerald-800 transition">
               <i data-lucide="package-check" class="w-3.5 h-3.5"></i>
               <span>Mark Shipment Delivered</span>
             </button>`
          : `<div class="flex items-center gap-2">
               <span class="text-xs font-medium text-emerald-800 inline-flex items-center gap-1"><i data-lucide="check" class="w-3.5 h-3.5"></i>In closet</span>
               <button type="button" data-action="revert-order" data-group="${escapeHtml(s.groupKey)}" class="text-xs text-[#57534E] hover:text-[#1C1917] underline">Undo</button>
             </div>`}
      </div>
    </div>
  `).join('');
}

function renderAnalytics() {
  const catCounts = {};
  const statCounts = { Owned: 0, 'In Transit': 0, Watchlist: 0 };
  const seasonCounts = { 'All-Season': 0, 'Fall / Winter': 0, 'Spring / Summer': 0 };
  let totalWears = 0;
  let totalCareChecks = 0;

  state.items.forEach((item) => {
    catCounts[item.category] = (catCounts[item.category] || 0) + 1;
    statCounts[item.status] = (statCounts[item.status] || 0) + 1;
    const seas = item.season || 'All-Season';
    seasonCounts[seas] = (seasonCounts[seas] || 0) + 1;
    totalWears += Number(item.wears || 0);
    totalCareChecks += Array.isArray(item.careChecks) ? item.careChecks.length : 0;
  });

  const { savings, shippingAndDuty } = computeFinancialSummary(state.items);

  document.getElementById('total-wears-pill').textContent = `${totalWears} total wear${totalWears === 1 ? '' : 's'} logged`;
  document.getElementById('analytics-savings').textContent = formatMultiCurrencyMap(savings, '$0.00');
  document.getElementById('analytics-duties').textContent = formatMultiCurrencyMap(shippingAndDuty, '$0.00');
  document.getElementById('analytics-care').textContent = `${totalCareChecks} check${totalCareChecks === 1 ? '' : 's'} completed`;

  const hasItems = state.items.length > 0;
  const catLabels = hasItems ? Object.keys(catCounts) : ['Empty Closet'];
  const catValues = hasItems ? Object.values(catCounts) : [1];
  const catColors = hasItems
    ? ['#1E3A5F', '#9A5B25', '#4B5563', '#2F6F4E', '#B4845C', '#6B7280', '#1C1917']
    : ['#E7E2D8'];

  const catCtx = document.getElementById('chart-category');
  if (catCtx) {
    if (categoryChart) categoryChart.destroy();
    categoryChart = new Chart(catCtx, {
      type: 'doughnut',
      data: {
        labels: catLabels,
        datasets: [{
          data: catValues,
          backgroundColor: catColors,
          borderWidth: 2,
          borderColor: '#FFFFFF',
        }],
      },
      options: {
        responsive: true,
        maintainAspectRatio: false,
        plugins: {
          legend: { position: 'bottom', labels: { usePointStyle: true, padding: 12, color: '#1C1917', font: { size: 11 } } },
        },
        cutout: '62%',
      },
    });
  }

  const statCtx = document.getElementById('chart-status');
  if (statCtx) {
    if (statusChart) statusChart.destroy();
    statusChart = new Chart(statCtx, {
      type: 'bar',
      data: {
        labels: ['Owned', 'In Transit', 'Watchlist'],
        datasets: [{
          label: 'Items',
          data: [statCounts.Owned, statCounts['In Transit'], statCounts.Watchlist],
          backgroundColor: ['#047857', '#9A5B25', '#1E3A5F'],
          borderRadius: 8,
          barThickness: 30,
        }],
      },
      options: {
        indexAxis: 'y',
        responsive: true,
        maintainAspectRatio: false,
        plugins: { legend: { display: false } },
        scales: {
          x: { beginAtZero: true, ticks: { stepSize: 1, color: '#57534E' }, grid: { color: '#EFECE5' } },
          y: { ticks: { color: '#1C1917', font: { weight: '500' } }, grid: { display: false } },
        },
      },
    });
  }

  const seasCtx = document.getElementById('chart-season');
  if (seasCtx) {
    if (seasonChart) seasonChart.destroy();
    const seasValues = Object.values(seasonCounts);
    const nonZeroSeason = seasValues.some((v) => v > 0);
    seasonChart = new Chart(seasCtx, {
      type: 'doughnut',
      data: {
        labels: nonZeroSeason ? Object.keys(seasonCounts) : ['Empty Closet'],
        datasets: [{
          data: nonZeroSeason ? seasValues : [1],
          backgroundColor: nonZeroSeason ? ['#57534E', '#9A5B25', '#1E3A5F'] : ['#E7E2D8'],
          borderWidth: 2,
          borderColor: '#FFFFFF',
        }],
      },
      options: {
        responsive: true,
        maintainAspectRatio: false,
        plugins: {
          legend: { position: 'bottom', labels: { usePointStyle: true, padding: 12, color: '#1C1917', font: { size: 11 } } },
        },
        cutout: '58%',
      },
    });
  }

  const tbody = document.getElementById('ledger-tbody');
  if (state.items.length === 0) {
    tbody.innerHTML = `<tr><td colspan="7" class="py-8 px-4 text-center text-xs text-[#57534E]">No wardrobe items yet. Add pieces or import a backup to calculate cost-per-wear.</td></tr>`;
    return;
  }

  const sorted = [...state.items].sort((a, b) => approxUsdValue(b) - approxUsdValue(a));
  tbody.innerHTML = sorted.map((item) => {
    const paidStr = item.price !== null && item.price !== undefined
      ? formatMoney(item.price, item.currency)
      : '—';
    let landedStr = paidStr;
    if (item.price !== null && item.price !== undefined) {
      const baseAndShip = Number(item.price) + Number(item.shippingCost || 0);
      landedStr = formatMoney(baseAndShip, item.currency) + (item.dutyUsd ? ` + $${Number(item.dutyUsd).toFixed(2)}` : '');
    }
    const wears = Number(item.wears || 0);
    const cpwStr = (item.price && wears > 0)
      ? formatMoney(Number(item.price) / wears, item.currency)
      : '—';
    return `
      <tr class="hover:bg-[#FAF9F6]">
        <td class="py-3 px-4 font-medium text-[#1C1917]">
          <button type="button" data-action="ledger-detail" data-id="${escapeHtml(item.id)}" class="text-left hover:text-[#9A5B25] transition">${escapeHtml(item.name)}</button>
        </td>
        <td class="py-3 px-4 text-[#57534E]">${escapeHtml(item.brand)}</td>
        <td class="py-3 px-4"><span class="px-2 py-0.5 rounded-full text-[11px] font-medium ${statusBadgeClass(item.status)}">${escapeHtml(item.status)}</span></td>
        <td class="py-3 px-4 text-right font-medium text-[#1C1917]">${escapeHtml(paidStr)}</td>
        <td class="py-3 px-4 text-right text-xs text-[#57534E]">${escapeHtml(landedStr)}</td>
        <td class="py-3 px-4">
          <div class="flex items-center justify-center gap-1.5">
            <button type="button" data-action="ledger-unwear" data-id="${escapeHtml(item.id)}" aria-label="Decrease wears" class="w-6 h-6 rounded border border-[#DFD9CE] bg-white text-[#57534E] hover:bg-[#EFECE5] flex items-center justify-center text-xs" ${wears === 0 ? 'disabled' : ''}>−</button>
            <span class="w-6 text-center text-xs font-semibold text-[#1C1917]">${wears}</span>
            <button type="button" data-action="ledger-wear" data-id="${escapeHtml(item.id)}" aria-label="Increase wears" class="w-6 h-6 rounded bg-[#1C1917] text-white hover:bg-[#292524] flex items-center justify-center text-xs">+</button>
          </div>
        </td>
        <td class="py-3 px-4 text-right font-semibold text-[#1E3A5F]">${escapeHtml(cpwStr)}</td>
      </tr>
    `;
  }).join('');
}

function renderOutfitSlotPreview(item) {
  if (!item) {
    return `<div class="p-2.5 rounded-lg bg-white border border-dashed border-[#DFD9CE] text-xs text-[#57534E]">Add a piece in this category to pair it.</div>`;
  }
  const swatch = item.swatchHex || inferSwatchHex(item.color, item.category);
  return `
    <div class="flex items-center gap-3 p-2 rounded-lg bg-white border border-[#E7E2D8]">
      ${item.image
        ? `<img src="${item.image}" alt="${escapeHtml(item.name)}" class="w-12 h-12 rounded-md object-cover shrink-0 border border-[#E7E2D8]" />`
        : `<div class="w-12 h-12 rounded-md flex items-center justify-center text-white shrink-0" style="background-color:${escapeHtml(swatch)}">
             <i data-lucide="${categoryIcon(item.category)}" class="w-5 h-5"></i>
           </div>`}
      <div class="min-w-0 flex-1">
        <p class="text-xs font-semibold text-[#1C1917] truncate">${escapeHtml(item.name)}</p>
        <p class="text-[11px] text-[#57534E] truncate">${escapeHtml(item.brand)} · ${escapeHtml(item.size || 'Std')}</p>
        <span class="inline-block mt-0.5 px-1.5 py-0.2 rounded text-[10px] font-medium ${statusBadgeClass(item.status)}">${escapeHtml(item.status)}</span>
      </div>
    </div>
  `;
}

function updateOutfitPreview() {
  const showPiece = (selectId, previewId) => {
    const id = document.getElementById(selectId).value;
    const item = state.items.find((i) => i.id === id);
    document.getElementById(previewId).innerHTML = renderOutfitSlotPreview(item);
  };
  showPiece('outfit-top', 'preview-top');
  showPiece('outfit-bottom', 'preview-bottom');
  showPiece('outfit-shoes', 'preview-shoes');
  refreshIcons();
}

function renderSizingAndOutfits() {
  const grid = document.getElementById('sizing-grid');
  if (state.sizes.length === 0) {
    grid.innerHTML = `
      <div class="col-span-full p-6 rounded-xl bg-[#FAF9F6] border border-dashed border-[#DFD9CE] text-center space-y-2">
        <p class="text-xs font-medium text-[#1C1917]">No measurements saved yet</p>
        <p class="text-xs text-[#57534E]">Click <strong>Add Measurement</strong> above to record shirt neck/sleeve, trouser waist, or shoe lasts.</p>
      </div>
    `;
  } else {
    grid.innerHTML = state.sizes.map((sz) => `
      <div data-action="edit-size" data-id="${escapeHtml(sz.id)}" class="cursor-pointer p-4 rounded-xl bg-[#FAF9F6] border border-[#E7E2D8] hover:border-[#9A5B25]/50 transition flex flex-col justify-between gap-2">
        <div class="flex items-start justify-between gap-2">
          <div>
            <p class="text-xs font-medium text-[#57534E]">${escapeHtml(sz.label)}</p>
            <p class="text-lg font-bold text-[#1C1917] mt-0.5">${escapeHtml(sz.value)}</p>
          </div>
          <span class="p-1.5 rounded-lg text-[#57534E] hover:bg-[#EFECE5] hover:text-[#1C1917]">
            <i data-lucide="pencil" class="w-3.5 h-3.5"></i>
          </span>
        </div>
        ${sz.note ? `<p class="text-xs text-[#57534E]">${escapeHtml(sz.note)}</p>` : ''}
      </div>
    `).join('');
  }

  const tops = state.items.filter((i) => ['Shirts', 'Knitwear', 'Outerwear', 'Tailoring'].includes(i.category));
  const bottoms = state.items.filter((i) => i.category === 'Trousers');
  const shoes = state.items.filter((i) => i.category === 'Footwear');

  const fillSelect = (selId, list, fallbackLabel) => {
    const sel = document.getElementById(selId);
    const prev = sel.value;
    if (list.length === 0) {
      sel.innerHTML = `<option value="">No ${fallbackLabel} yet</option>`;
      return;
    }
    sel.innerHTML = list.map((i) => `<option value="${escapeHtml(i.id)}">${escapeHtml(i.name)} (${escapeHtml(i.brand)})</option>`).join('');
    if (list.some((i) => i.id === prev)) sel.value = prev;
  };

  fillSelect('outfit-top', tops, 'tops');
  fillSelect('outfit-bottom', bottoms, 'trousers');
  fillSelect('outfit-shoes', shoes, 'footwear');
  updateOutfitPreview();

  const savedEl = document.getElementById('saved-outfits-list');
  if (state.outfits.length === 0) {
    savedEl.innerHTML = `<p class="text-xs text-[#57534E] col-span-full">No saved outfits yet. Choose pieces above and click Save Outfit.</p>`;
  } else {
    savedEl.innerHTML = state.outfits.map((o) => {
      const pieces = [
        state.items.find((i) => i.id === o.topId),
        state.items.find((i) => i.id === o.bottomId),
        state.items.find((i) => i.id === o.shoesId),
      ];
      const [top, bot, shoe] = pieces;
      const validPieces = pieces.filter(Boolean);
      const allReady = validPieces.length > 0 && validPieces.every((p) => p.status === 'Owned');

      return `
        <div class="p-4 rounded-xl bg-[#FAF9F6] border border-[#E7E2D8] flex flex-col justify-between gap-3">
          <div class="flex items-start justify-between gap-2">
            <div>
              <div class="flex items-center gap-2">
                <h4 class="text-sm font-semibold text-[#1C1917]">${escapeHtml(o.name)}</h4>
                <span class="px-2 py-0.5 rounded-full text-[10px] font-medium ${allReady ? 'bg-emerald-700/10 text-emerald-800' : 'bg-[#9A5B25]/12 text-[#9A5B25]'}">
                  ${allReady ? 'Ready in Closet' : 'Includes Incoming / Watch'}
                </span>
              </div>
            </div>
            <button type="button" data-action="delete-outfit" data-id="${escapeHtml(o.id)}" aria-label="Delete outfit" class="p-1.5 rounded-lg text-[#57534E] hover:bg-red-50 hover:text-red-700">
              <i data-lucide="trash-2" class="w-3.5 h-3.5"></i>
            </button>
          </div>

          <div class="space-y-1.5 text-xs">
            <p class="text-[#57534E]"><strong class="text-[#1C1917]">Top:</strong> ${escapeHtml(top ? top.name : '—')}</p>
            <p class="text-[#57534E]"><strong class="text-[#1C1917]">Bottom:</strong> ${escapeHtml(bot ? bot.name : '—')}</p>
            <p class="text-[#57534E]"><strong class="text-[#1C1917]">Footwear:</strong> ${escapeHtml(shoe ? shoe.name : '—')}</p>
          </div>

          <div class="flex items-center justify-between pt-2 border-t border-[#E7E2D8]/70">
            <button type="button" data-action="load-outfit" data-id="${escapeHtml(o.id)}" class="text-xs font-medium text-[#1E3A5F] hover:underline">Load in Studio</button>
            <button type="button" data-action="wear-outfit" data-id="${escapeHtml(o.id)}" class="inline-flex items-center gap-1 px-2.5 py-1 text-xs font-medium bg-[#1C1917] text-white rounded-lg hover:bg-[#292524] transition">
              <i data-lucide="plus" class="w-3 h-3"></i>
              <span>Log Outfit Wear</span>
            </button>
          </div>
        </div>
      `;
    }).join('');
  }
}

function openDetailModal(id) {
  const item = state.items.find((i) => i.id === id);
  if (!item) return;
  activeDetailItemId = id;

  document.getElementById('detail-brand').textContent = `${item.brand} · ${item.category}`;
  document.getElementById('detail-title').textContent = item.name;

  const tasks = CARE_TASKS_BY_CATEGORY[item.category] || CARE_TASKS_BY_CATEGORY.Default;
  const checkedSet = new Set(Array.isArray(item.careChecks) ? item.careChecks : []);
  const wears = Number(item.wears || 0);
  const cpw = (item.price && wears > 0) ? formatMoney(Number(item.price) / wears, item.currency) : 'Log 1st wear to calculate';
  const swatch = item.swatchHex || inferSwatchHex(item.color, item.category);

  const body = document.getElementById('detail-body');
  body.innerHTML = `
    ${item.image
      ? `<div class="aspect-[16/10] w-full rounded-xl overflow-hidden bg-[#EFECE5] border border-[#E7E2D8]">
           <img src="${item.image}" alt="${escapeHtml(item.name)}" class="w-full h-full object-cover" />
         </div>`
      : `<div class="p-4 rounded-xl bg-[#FAF9F6] border border-[#E7E2D8] flex items-center justify-between">
           <div class="flex items-center gap-3">
             <div class="w-11 h-11 rounded-xl flex items-center justify-center text-white" style="background-color:${escapeHtml(swatch)}">
               <i data-lucide="${categoryIcon(item.category)}" class="w-5 h-5"></i>
             </div>
             <div>
               <p class="text-sm font-semibold text-[#1C1917]">${escapeHtml(item.color || item.category)}</p>
               <p class="text-xs text-[#57534E]">Size ${escapeHtml(item.size || 'Standard')}</p>
             </div>
           </div>
           <button type="button" data-detail-action="photo" class="inline-flex items-center gap-1.5 px-3 py-1.5 text-xs font-medium bg-white border border-[#DFD9CE] rounded-lg hover:bg-[#EFECE5]">
             <i data-lucide="camera" class="w-3.5 h-3.5 text-[#9A5B25]"></i>
             <span>Upload Photo</span>
           </button>
         </div>`}

    <div class="grid grid-cols-2 sm:grid-cols-4 gap-2.5 text-xs">
      <div class="p-3 rounded-xl bg-[#FAF9F6] border border-[#E7E2D8]">
        <span class="text-[#57534E]">Status</span>
        <p class="font-semibold text-[#1C1917] mt-0.5">${escapeHtml(item.status)}</p>
      </div>
      <div class="p-3 rounded-xl bg-[#FAF9F6] border border-[#E7E2D8]">
        <span class="text-[#57534E]">Size / Fit</span>
        <p class="font-semibold text-[#1C1917] mt-0.5">${escapeHtml(item.size || '—')}</p>
      </div>
      <div class="p-3 rounded-xl bg-[#FAF9F6] border border-[#E7E2D8]">
        <span class="text-[#57534E]">Wears Logged</span>
        <p class="font-semibold text-[#1C1917] mt-0.5">${wears}${item.lastWorn ? ` · ${escapeHtml(item.lastWorn)}` : ''}</p>
      </div>
      <div class="p-3 rounded-xl bg-[#FAF9F6] border border-[#E7E2D8]">
        <span class="text-[#57534E]">Cost / Wear</span>
        <p class="font-semibold text-[#1E3A5F] mt-0.5">${escapeHtml(cpw)}</p>
      </div>
    </div>

    ${item.orderRef || item.notes || item.tracking ? `
      <div class="p-3.5 rounded-xl bg-[#FAF9F6] border border-[#E7E2D8] text-xs space-y-1">
        ${item.orderRef || item.tracking
          ? `<p class="font-semibold text-[#1C1917]">Provenance: ${escapeHtml(item.orderRef || 'Order')}${item.tracking ? ` (${escapeHtml(item.carrier || 'Carrier')}: ${escapeHtml(item.tracking)})` : ''}</p>`
          : ''}
        ${item.notes ? `<p class="text-[#57534E] leading-relaxed">${escapeHtml(item.notes)}</p>` : ''}
      </div>
    ` : ''}

    <div class="space-y-2">
      <div class="flex items-center justify-between">
        <h4 class="text-xs font-semibold uppercase tracking-wider text-[#57534E]">Garment &amp; Footwear Care Checklist</h4>
        <span class="text-xs text-[#57534E]">${checkedSet.size} / ${tasks.length} done</span>
      </div>
      <div class="space-y-1.5">
        ${tasks.map((t) => {
          const done = checkedSet.has(t.id);
          return `
            <label class="flex items-center gap-2.5 p-2.5 rounded-lg border ${done ? 'bg-emerald-50/50 border-emerald-700/20' : 'bg-[#FAF9F6] border-[#E7E2D8]'} cursor-pointer text-xs">
              <input type="checkbox" data-care-id="${escapeHtml(t.id)}" ${done ? 'checked' : ''} class="rounded text-[#1E3A5F] focus:ring-[#1E3A5F]" />
              <span class="${done ? 'line-through text-[#78716C]' : 'text-[#1C1917] font-medium'}">${escapeHtml(t.label)}</span>
            </label>
          `;
        }).join('')}
      </div>
    </div>

    <div class="flex flex-wrap items-center justify-between gap-2 pt-3 border-t border-[#EFECE5]">
      <div class="flex items-center gap-2">
        <button type="button" data-detail-action="wear" class="inline-flex items-center gap-1.5 px-3 py-2 text-xs font-medium bg-[#1C1917] text-white rounded-lg hover:bg-[#292524]">
          <i data-lucide="plus" class="w-3.5 h-3.5"></i>
          <span>Log Wear</span>
        </button>
        ${wears > 0 ? `<button type="button" data-detail-action="unwear" class="px-3 py-2 text-xs font-medium bg-[#FAF9F6] border border-[#DFD9CE] text-[#1C1917] rounded-lg hover:bg-[#EFECE5]">−1 Wear</button>` : ''}
      </div>
      <button type="button" data-detail-action="edit" class="inline-flex items-center gap-1.5 px-3 py-2 text-xs font-medium bg-white border border-[#DFD9CE] text-[#1C1917] rounded-lg hover:bg-[#EFECE5]">
        <i data-lucide="pencil" class="w-3.5 h-3.5"></i>
        <span>Edit Details</span>
      </button>
    </div>
  `;

  document.getElementById('detail-modal').classList.remove('hidden');
  refreshIcons();
}

function closeDetailModal() {
  document.getElementById('detail-modal').classList.add('hidden');
  activeDetailItemId = null;
}

function switchTab(tab) {
  state.activeTab = tab;
  document.querySelectorAll('.tab-btn').forEach((btn) => {
    btn.classList.toggle('active', btn.dataset.tab === tab);
  });
  ['closet', 'shipments', 'analytics', 'sizing'].forEach((t) => {
    document.getElementById(`view-${t}`).classList.toggle('hidden', t !== tab);
  });
  if (tab === 'analytics') renderAnalytics();
  if (tab === 'shipments') renderShipments();
  if (tab === 'sizing') renderSizingAndOutfits();
  refreshIcons();
}

function renderAll() {
  updateKPIs();
  renderCategoryPills();
  renderClosetGrid();
  if (state.activeTab === 'shipments') renderShipments();
  if (state.activeTab === 'analytics') renderAnalytics();
  if (state.activeTab === 'sizing') renderSizingAndOutfits();
  if (activeDetailItemId) openDetailModal(activeDetailItemId);
  refreshIcons();
}

function setModalPhotoPreview(src) {
  pendingModalImage = src || null;
  const wrap = document.getElementById('field-photo-preview-wrap');
  const img = document.getElementById('field-photo-preview');
  const clearBtn = document.getElementById('btn-clear-photo');
  if (pendingModalImage) {
    img.src = pendingModalImage;
    wrap.classList.remove('hidden');
    clearBtn.classList.remove('hidden');
  } else {
    img.src = '';
    wrap.classList.add('hidden');
    clearBtn.classList.add('hidden');
  }
}

function openItemModal(editId = null, presetStatus = null) {
  const modal = document.getElementById('item-modal');
  const title = document.getElementById('modal-title');
  const form = document.getElementById('item-form');
  const disclosure = document.getElementById('order-details-disclosure');
  form.reset();

  if (editId) {
    const item = state.items.find((i) => i.id === editId);
    if (!item) return;
    title.textContent = 'Edit Clothing Item';
    document.getElementById('field-id').value = item.id;
    document.getElementById('field-name').value = item.name || '';
    document.getElementById('field-brand').value = item.brand || '';
    document.getElementById('field-category').value = item.category || 'Trousers';
    document.getElementById('field-size').value = item.size || '';
    document.getElementById('field-color').value = item.color || '';
    document.getElementById('field-status').value = item.status || 'Owned';
    document.getElementById('field-season').value = item.season || 'All-Season';
    document.getElementById('field-price').value = item.price !== null && item.price !== undefined ? item.price : '';
    document.getElementById('field-currency').value = item.currency || 'USD';
    document.getElementById('field-retail-price').value = item.retailPrice ?? '';
    document.getElementById('field-shipping-cost').value = item.shippingCost ?? '';
    document.getElementById('field-duty-usd').value = item.dutyUsd ?? '';
    document.getElementById('field-order-ref').value = item.orderRef || '';
    document.getElementById('field-order-date').value = item.orderDate || '';
    document.getElementById('field-carrier').value = item.carrier || '';
    document.getElementById('field-tracking').value = item.tracking || '';
    document.getElementById('field-notes').value = item.notes || '';
    disclosure.open = Boolean(item.orderRef || item.tracking || item.retailPrice || item.shippingCost || item.dutyUsd || item.status === 'In Transit');
    setModalPhotoPreview(item.image || null);
  } else {
    title.textContent = presetStatus === 'In Transit' ? 'Add Incoming Order Item' : 'Add Clothing Item';
    document.getElementById('field-id').value = '';
    if (presetStatus) {
      document.getElementById('field-status').value = presetStatus;
    }
    disclosure.open = presetStatus === 'In Transit';
    setModalPhotoPreview(null);
  }
  modal.classList.remove('hidden');
  setTimeout(() => document.getElementById('field-name').focus(), 40);
}

function closeItemModal() {
  document.getElementById('item-modal').classList.add('hidden');
}

function openSizeModal(editId) {
  const modal = document.getElementById('size-modal');
  const title = document.getElementById('size-modal-title');
  const delBtn = document.getElementById('btn-delete-size');
  document.getElementById('size-form').reset();
  if (editId) {
    const sz = state.sizes.find((s) => s.id === editId);
    if (!sz) return;
    title.textContent = 'Edit Measurement';
    document.getElementById('size-field-id').value = sz.id;
    document.getElementById('size-field-label').value = sz.label;
    document.getElementById('size-field-value').value = sz.value;
    document.getElementById('size-field-note').value = sz.note || '';
    delBtn.classList.remove('hidden');
  } else {
    title.textContent = 'Add Measurement';
    document.getElementById('size-field-id').value = '';
    delBtn.classList.add('hidden');
  }
  modal.classList.remove('hidden');
}

function adjustWear(item, delta) {
  if (!item) return;
  const next = Math.max(0, (Number(item.wears) || 0) + delta);
  item.wears = next;
  if (delta > 0) item.lastWorn = getTodayLabel();
  if (next === 0) item.lastWorn = null;
  persistState();
  renderAll();
}

function wearOutfitPieces(pieceIds, label) {
  const touched = [];
  const today = getTodayLabel();
  pieceIds.filter(Boolean).forEach((id) => {
    const it = state.items.find((i) => i.id === id);
    if (it) {
      it.wears = (Number(it.wears) || 0) + 1;
      it.lastWorn = today;
      touched.push(it.name);
    }
  });
  if (touched.length > 0) {
    persistState();
    renderAll();
    showToast(`Logged wear for ${label} (${touched.length} pieces)`);
  } else {
    showToast('Select at least one piece to log an outfit wear');
  }
}

function handleItemAction(action, id) {
  const idx = state.items.findIndex((i) => i.id === id);
  if (idx === -1) return;
  const item = state.items[idx];

  if (action === 'fav') {
    item.favorite = !item.favorite;
    persistState();
    renderAll();
  } else if (action === 'wear') {
    adjustWear(item, 1);
    showToast(`Logged wear #${item.wears} for ${item.name}`);
  } else if (action === 'unwear') {
    adjustWear(item, -1);
    showToast(`Updated wears to ${item.wears} for ${item.name}`);
  } else if (action === 'deliver') {
    const prevStatus = item.status;
    item.status = 'Owned';
    persistState();
    renderAll();
    showToast(`Moved "${item.name}" to your Closet`, () => {
      item.status = prevStatus;
      persistState();
      renderAll();
    });
  } else if (action === 'upload-photo') {
    quickUploadTargetId = id;
    document.getElementById('quick-photo-input').click();
  } else if (action === 'detail') {
    openDetailModal(id);
  } else if (action === 'edit') {
    openItemModal(id);
  } else if (action === 'delete') {
    const removed = clone(item);
    const removedIndex = idx;
    state.items.splice(idx, 1);
    persistState();
    renderAll();
    showToast(`Removed "${removed.name}"`, () => {
      state.items.splice(Math.min(removedIndex, state.items.length), 0, removed);
      persistState();
      renderAll();
    });
  }
}

function copyText(text) {
  if (navigator.clipboard && navigator.clipboard.writeText) {
    navigator.clipboard.writeText(text)
      .then(() => showToast('Tracking number copied'))
      .catch(() => fallbackCopy(text));
  } else {
    fallbackCopy(text);
  }
}

function fallbackCopy(text) {
  const ta = document.createElement('textarea');
  ta.value = text;
  document.body.appendChild(ta);
  ta.select();
  try {
    document.execCommand('copy');
    showToast('Tracking number copied');
  } catch (_) {
    showToast('Copy unavailable');
  }
  ta.remove();
}

function parseAndImportContent(raw) {
  const trimmed = (raw || '').trim();
  if (!trimmed) {
    showToast('No content found to import');
    return false;
  }

  let importedItems = 0;
  let importedSizes = 0;
  let importedOutfits = 0;

  try {
    const parsed = JSON.parse(trimmed);

    // Case 1: Full Wardrobe Backup object ({ items, sizes, outfits })
    if (parsed && !Array.isArray(parsed) && Array.isArray(parsed.items)) {
      const existingIds = new Set(state.items.map((i) => i.id));
      parsed.items.forEach((entry) => {
        if (entry && entry.name) {
          const hydrated = hydrateItem(entry);
          if (existingIds.has(hydrated.id)) {
            const idx = state.items.findIndex((i) => i.id === hydrated.id);
            state.items[idx] = hydrated;
          } else {
            state.items.push(hydrated);
            existingIds.add(hydrated.id);
          }
          importedItems++;
        }
      });

      if (Array.isArray(parsed.sizes)) {
        const sizeIds = new Set(state.sizes.map((s) => s.id));
        parsed.sizes.forEach((sz) => {
          if (sz && sz.label && sz.value) {
            const id = sz.id || `sz-${Date.now()}-${Math.random().toString(36).slice(2, 5)}`;
            if (!sizeIds.has(id)) {
              state.sizes.push({ id, label: String(sz.label), value: String(sz.value), note: String(sz.note || '') });
              sizeIds.add(id);
              importedSizes++;
            }
          }
        });
      }

      if (Array.isArray(parsed.outfits)) {
        const outfitIds = new Set(state.outfits.map((o) => o.id));
        parsed.outfits.forEach((o) => {
          if (o && o.name) {
            const id = o.id || `outfit-${Date.now()}-${Math.random().toString(36).slice(2, 5)}`;
            if (!outfitIds.has(id)) {
              state.outfits.push({
                id,
                name: String(o.name),
                topId: o.topId || '',
                bottomId: o.bottomId || '',
                shoesId: o.shoesId || '',
              });
              outfitIds.add(id);
              importedOutfits++;
            }
          }
        });
      }
    } else {
      // Case 2: JSON Array or single item object
      const arr = Array.isArray(parsed) ? parsed : [parsed];
      arr.forEach((entry) => {
        if (entry && entry.name) {
          state.items.unshift(hydrateItem({
            ...entry,
            id: entry.id || `imp-${Date.now()}-${Math.random().toString(36).slice(2, 6)}`,
          }));
          importedItems++;
        }
      });
    }
  } catch (_) {
    // Case 3: CSV rows
    const lines = trimmed.split(/\r?\n/).map((l) => l.trim()).filter(Boolean);
    lines.forEach((line, idx) => {
      if (idx === 0 && line.toLowerCase().startsWith('name,')) return;
      const parts = line.split(',').map((p) => p.trim().replace(/^"|"$/g, '').replace(/""/g, '"'));
      if (parts[0]) {
        state.items.unshift(hydrateItem({
          id: `csv-${Date.now()}-${idx}`,
          name: parts[0],
          brand: parts[1] || 'Unbranded',
          category: parts[2] || 'Shirts',
          size: parts[3] || '',
          color: parts[4] || '',
          status: ['Owned', 'In Transit', 'Watchlist'].includes(parts[5]) ? parts[5] : 'Owned',
          season: parts[6] && ['All-Season', 'Fall / Winter', 'Spring / Summer'].includes(parts[6]) ? parts[6] : 'All-Season',
          price: parts[6] && !Number.isNaN(Number(parts[6])) ? Number(parts[6]) : (parts[7] && !Number.isNaN(Number(parts[7])) ? Number(parts[7]) : null),
          currency: parts[8] || 'USD',
          wears: parts[9] ? Number(parts[9]) : 0,
          lastWorn: parts[10] || null,
          notes: parts[11] || '',
        }));
        importedItems++;
      }
    });
  }

  if (importedItems > 0 || importedSizes > 0 || importedOutfits > 0) {
    persistState();
    renderAll();
    const extra = [];
    if (importedSizes > 0) extra.push(`${importedSizes} sizes`);
    if (importedOutfits > 0) extra.push(`${importedOutfits} outfits`);
    showToast(`Imported ${importedItems} item${importedItems === 1 ? '' : 's'}${extra.length ? ` (${extra.join(', ')})` : ''}`);
    return true;
  }

  showToast('Could not parse items — check JSON or CSV format');
  return false;
}

function loadDemoSampleCloset() {
  const previousSnapshot = {
    items: clone(state.items),
    sizes: clone(state.sizes),
    outfits: clone(state.outfits),
  };
  state.items = clone(DEMO_ITEMS).map(hydrateItem);
  state.sizes = clone(DEMO_SIZES);
  state.outfits = clone(DEMO_OUTFITS);
  persistState();
  document.getElementById('io-modal').classList.add('hidden');
  renderAll();
  showToast('Loaded generic sample demo closet', () => {
    state.items = previousSnapshot.items;
    state.sizes = previousSnapshot.sizes;
    state.outfits = previousSnapshot.outfits;
    persistState();
    renderAll();
  });
}

function clearEntireWardrobe() {
  if (state.items.length === 0 && state.sizes.length === 0 && state.outfits.length === 0) {
    showToast('Wardrobe is already empty');
    return;
  }
  const previousSnapshot = {
    items: clone(state.items),
    sizes: clone(state.sizes),
    outfits: clone(state.outfits),
  };
  state.items = [];
  state.sizes = [];
  state.outfits = [];
  persistState();
  document.getElementById('io-modal').classList.add('hidden');
  renderAll();
  showToast('Cleared wardrobe vault', () => {
    state.items = previousSnapshot.items;
    state.sizes = previousSnapshot.sizes;
    state.outfits = previousSnapshot.outfits;
    persistState();
    renderAll();
  });
}

function closeAllModals() {
  closeItemModal();
  closeDetailModal();
  document.getElementById('size-modal').classList.add('hidden');
  document.getElementById('io-modal').classList.add('hidden');
}

function bindEvents() {
  // Tabs & KPI shortcut
  document.querySelectorAll('.tab-btn').forEach((btn) => {
    btn.addEventListener('click', () => switchTab(btn.dataset.tab));
  });
  document.getElementById('kpi-card-transit').addEventListener('click', () => switchTab('shipments'));

  // macOS & Standard Keyboard Shortcuts
  document.addEventListener('keydown', (e) => {
    const mod = e.metaKey || e.ctrlKey;
    if (e.key === 'Escape') {
      closeAllModals();
      return;
    }
    if (mod && e.key.toLowerCase() === 'n') {
      e.preventDefault();
      closeAllModals();
      openItemModal(null);
      return;
    }
    if (mod && e.key.toLowerCase() === 'i') {
      e.preventDefault();
      closeAllModals();
      document.getElementById('io-modal').classList.remove('hidden');
      return;
    }
    if (mod && ['1', '2', '3', '4'].includes(e.key)) {
      e.preventDefault();
      const tabs = ['closet', 'shipments', 'analytics', 'sizing'];
      switchTab(tabs[Number(e.key) - 1]);
      return;
    }
    if ((mod && e.key.toLowerCase() === 'f') || (e.key === '/' && !['INPUT', 'TEXTAREA', 'SELECT'].includes(document.activeElement?.tagName))) {
      if (state.items.length > 0) {
        e.preventDefault();
        if (state.activeTab !== 'closet') switchTab('closet');
        document.getElementById('search-input').focus();
      }
    }
  });

  // First-Run Onboarding CTAs
  document.getElementById('btn-onboard-add').addEventListener('click', () => openItemModal(null));
  document.getElementById('btn-onboard-import').addEventListener('click', async () => {
    const picked = await pickAndReadImportFile();
    if (picked) parseAndImportContent(picked.content);
  });
  document.getElementById('btn-onboard-demo').addEventListener('click', loadDemoSampleCloset);

  // Quick photo uploader on cards / detail drawer
  document.getElementById('quick-photo-input').addEventListener('change', (e) => {
    const file = e.target.files && e.target.files[0];
    if (!file || !quickUploadTargetId) return;
    const targetId = quickUploadTargetId;
    compressImageFile(file, (dataUrl) => {
      const item = state.items.find((i) => i.id === targetId);
      if (item) {
        item.image = dataUrl;
        persistState();
        renderAll();
        showToast(`Added photo to "${item.name}"`);
      }
    });
    e.target.value = '';
  });

  // Modal photo uploader
  document.getElementById('field-photo').addEventListener('change', (e) => {
    const file = e.target.files && e.target.files[0];
    if (!file) return;
    compressImageFile(file, (dataUrl) => setModalPhotoPreview(dataUrl));
  });
  document.getElementById('btn-clear-photo').addEventListener('click', () => {
    document.getElementById('field-photo').value = '';
    setModalPhotoPreview(null);
  });

  // Auto-open order disclosure if user changes status to In Transit
  document.getElementById('field-status').addEventListener('change', (e) => {
    if (e.target.value === 'In Transit') {
      document.getElementById('order-details-disclosure').open = true;
    }
  });

  // Search & Filters
  document.getElementById('search-input').addEventListener('input', (e) => {
    state.searchQuery = e.target.value;
    renderClosetGrid();
    refreshIcons();
  });

  document.getElementById('status-filter').addEventListener('change', (e) => {
    state.statusFilter = e.target.value;
    renderClosetGrid();
    refreshIcons();
  });

  document.getElementById('season-filter').addEventListener('change', (e) => {
    state.seasonFilter = e.target.value;
    renderClosetGrid();
    refreshIcons();
  });

  document.getElementById('sort-select').addEventListener('change', (e) => {
    state.sortBy = e.target.value;
    renderClosetGrid();
    refreshIcons();
  });

  document.getElementById('btn-favorites-only').addEventListener('click', (e) => {
    state.favoritesOnly = !state.favoritesOnly;
    const btn = e.currentTarget;
    btn.classList.toggle('bg-[#9A5B25]', state.favoritesOnly);
    btn.classList.toggle('text-white', state.favoritesOnly);
    btn.classList.toggle('border-[#9A5B25]', state.favoritesOnly);
    renderClosetGrid();
    refreshIcons();
  });

  // Grid / Table view mode toggle
  const setViewMode = (mode) => {
    state.viewMode = mode;
    const gBtn = document.getElementById('btn-view-grid');
    const tBtn = document.getElementById('btn-view-table');
    gBtn.className = mode === 'grid'
      ? 'px-2.5 py-1.5 rounded-md text-xs font-medium bg-[#1C1917] text-white transition inline-flex items-center gap-1'
      : 'px-2.5 py-1.5 rounded-md text-xs font-medium text-[#57534E] hover:text-[#1C1917] transition inline-flex items-center gap-1';
    tBtn.className = mode === 'table'
      ? 'px-2.5 py-1.5 rounded-md text-xs font-medium bg-[#1C1917] text-white transition inline-flex items-center gap-1'
      : 'px-2.5 py-1.5 rounded-md text-xs font-medium text-[#57534E] hover:text-[#1C1917] transition inline-flex items-center gap-1';
    renderClosetGrid();
    refreshIcons();
  };
  document.getElementById('btn-view-grid').addEventListener('click', () => setViewMode('grid'));
  document.getElementById('btn-view-table').addEventListener('click', () => setViewMode('table'));

  document.getElementById('category-pills').addEventListener('click', (e) => {
    const btn = e.target.closest('button[data-cat]');
    if (!btn) return;
    state.categoryFilter = btn.dataset.cat;
    renderCategoryPills();
    renderClosetGrid();
    refreshIcons();
  });

  const resetFilters = () => {
    state.categoryFilter = 'All';
    state.statusFilter = 'All';
    state.seasonFilter = 'All';
    state.favoritesOnly = false;
    state.searchQuery = '';
    document.getElementById('search-input').value = '';
    document.getElementById('status-filter').value = 'All';
    document.getElementById('season-filter').value = 'All';
    const favBtn = document.getElementById('btn-favorites-only');
    favBtn.classList.remove('bg-[#9A5B25]', 'text-white', 'border-[#9A5B25]');
    renderAll();
  };
  document.getElementById('btn-clear-filters').addEventListener('click', resetFilters);
  document.getElementById('btn-empty-reset').addEventListener('click', resetFilters);

  // Delegated actions on Closet Grid & Table
  document.getElementById('items-grid').addEventListener('click', (e) => {
    const el = e.target.closest('[data-action]');
    if (!el) return;
    handleItemAction(el.dataset.action, el.dataset.id);
  });
  document.getElementById('items-table-tbody').addEventListener('click', (e) => {
    const el = e.target.closest('[data-action]');
    if (!el) return;
    handleItemAction(el.dataset.action, el.dataset.id);
  });

  // Detail & Care Modal interactions
  document.getElementById('btn-close-detail-modal').addEventListener('click', closeDetailModal);
  document.getElementById('detail-modal').addEventListener('click', (e) => {
    if (e.target.id === 'detail-modal') closeDetailModal();
  });
  document.getElementById('detail-body').addEventListener('change', (e) => {
    const cb = e.target.closest('input[data-care-id]');
    if (!cb || !activeDetailItemId) return;
    const item = state.items.find((i) => i.id === activeDetailItemId);
    if (!item) return;
    const set = new Set(Array.isArray(item.careChecks) ? item.careChecks : []);
    if (cb.checked) set.add(cb.dataset.careId);
    else set.delete(cb.dataset.careId);
    item.careChecks = Array.from(set);
    persistState();
    renderAll();
  });
  document.getElementById('detail-body').addEventListener('click', (e) => {
    const btn = e.target.closest('button[data-detail-action]');
    if (!btn || !activeDetailItemId) return;
    const item = state.items.find((i) => i.id === activeDetailItemId);
    if (!item) return;
    const act = btn.dataset.detailAction;
    if (act === 'wear') {
      adjustWear(item, 1);
      showToast(`Logged wear #${item.wears} for ${item.name}`);
    } else if (act === 'unwear') {
      adjustWear(item, -1);
    } else if (act === 'photo') {
      quickUploadTargetId = item.id;
      document.getElementById('quick-photo-input').click();
    } else if (act === 'edit') {
      const editId = item.id;
      closeDetailModal();
      openItemModal(editId);
    }
  });

  // Analytics Ledger actions
  document.getElementById('ledger-tbody').addEventListener('click', (e) => {
    const btn = e.target.closest('button[data-action]');
    if (!btn) return;
    const item = state.items.find((i) => i.id === btn.dataset.id);
    if (!item) return;
    if (btn.dataset.action === 'ledger-wear') adjustWear(item, 1);
    else if (btn.dataset.action === 'ledger-unwear') adjustWear(item, -1);
    else if (btn.dataset.action === 'ledger-detail') openDetailModal(item.id);
  });

  // Shipments header & delegated actions
  document.getElementById('btn-add-incoming').addEventListener('click', () => openItemModal(null, 'In Transit'));
  document.getElementById('shipments-container').addEventListener('click', (e) => {
    const btn = e.target.closest('button[data-action]');
    if (!btn) return;
    const act = btn.dataset.action;
    if (act === 'add-incoming-empty') {
      openItemModal(null, 'In Transit');
    } else if (act === 'copy-track') {
      copyText(btn.dataset.track);
    } else if (act === 'open-track-url') {
      launchExternalUrl(btn.dataset.url);
    } else if (act === 'deliver-order') {
      const groupKey = btn.dataset.group;
      let count = 0;
      state.items.forEach((item) => {
        const matches = groupKey === '__UNGROUPED_INCOMING__'
          ? (!item.orderRef && item.status === 'In Transit')
          : item.orderRef === groupKey;
        if (matches && item.status !== 'Owned') {
          item.status = 'Owned';
          count++;
        }
      });
      persistState();
      renderAll();
      showToast(`Marked ${count} item${count === 1 ? '' : 's'} as delivered`);
    } else if (act === 'revert-order') {
      const groupKey = btn.dataset.group;
      state.items.forEach((item) => {
        if (groupKey !== '__UNGROUPED_INCOMING__' && item.orderRef === groupKey) {
          item.status = 'In Transit';
        }
      });
      persistState();
      renderAll();
      showToast(`Reverted ${groupKey} back to In Transit`);
    }
  });

  // Add/Edit Item Modal
  document.getElementById('btn-open-add').addEventListener('click', () => openItemModal(null));
  document.getElementById('btn-close-modal').addEventListener('click', closeItemModal);
  document.getElementById('btn-cancel-modal').addEventListener('click', closeItemModal);
  document.getElementById('item-modal').addEventListener('click', (e) => {
    if (e.target.id === 'item-modal') closeItemModal();
  });

  document.getElementById('item-form').addEventListener('submit', (e) => {
    e.preventDefault();
    const editId = document.getElementById('field-id').value;
    const numOrNull = (elId) => {
      const v = document.getElementById(elId).value.trim();
      return v === '' || Number.isNaN(Number(v)) ? null : Number(v);
    };
    const colorVal = document.getElementById('field-color').value.trim();
    const catVal = document.getElementById('field-category').value;

    const payload = {
      name: document.getElementById('field-name').value.trim(),
      brand: document.getElementById('field-brand').value.trim(),
      category: catVal,
      size: document.getElementById('field-size').value.trim(),
      color: colorVal,
      swatchHex: inferSwatchHex(colorVal, catVal),
      status: document.getElementById('field-status').value,
      season: document.getElementById('field-season').value,
      price: numOrNull('field-price'),
      currency: document.getElementById('field-currency').value,
      retailPrice: numOrNull('field-retail-price'),
      shippingCost: numOrNull('field-shipping-cost'),
      dutyUsd: numOrNull('field-duty-usd'),
      orderRef: document.getElementById('field-order-ref').value.trim(),
      orderDate: document.getElementById('field-order-date').value.trim(),
      carrier: document.getElementById('field-carrier').value.trim(),
      tracking: document.getElementById('field-tracking').value.trim(),
      notes: document.getElementById('field-notes').value.trim(),
      image: pendingModalImage,
    };

    if (editId) {
      const idx = state.items.findIndex((i) => i.id === editId);
      if (idx !== -1) {
        state.items[idx] = hydrateItem({ ...state.items[idx], ...payload });
        showToast(`Updated "${payload.name}"`);
      }
    } else {
      state.items.unshift(hydrateItem({
        id: `item-${Date.now()}`,
        wears: 0,
        lastWorn: null,
        careChecks: [],
        favorite: false,
        ...payload,
      }));
      showToast(`Added "${payload.name}" to wardrobe`);
    }
    persistState();
    closeItemModal();
    renderAll();
  });

  // Sizing Modal
  document.getElementById('btn-add-size').addEventListener('click', () => openSizeModal(null));
  document.getElementById('btn-close-size-modal').addEventListener('click', () => document.getElementById('size-modal').classList.add('hidden'));
  document.getElementById('btn-cancel-size-modal').addEventListener('click', () => document.getElementById('size-modal').classList.add('hidden'));
  document.getElementById('sizing-grid').addEventListener('click', (e) => {
    const card = e.target.closest('[data-action="edit-size"]');
    if (card) openSizeModal(card.dataset.id);
  });
  document.getElementById('btn-delete-size').addEventListener('click', () => {
    const id = document.getElementById('size-field-id').value;
    if (!id) return;
    state.sizes = state.sizes.filter((s) => s.id !== id);
    persistState();
    document.getElementById('size-modal').classList.add('hidden');
    renderSizingAndOutfits();
    refreshIcons();
    showToast('Measurement removed');
  });
  document.getElementById('size-form').addEventListener('submit', (e) => {
    e.preventDefault();
    const id = document.getElementById('size-field-id').value;
    const label = document.getElementById('size-field-label').value.trim();
    const value = document.getElementById('size-field-value').value.trim();
    const note = document.getElementById('size-field-note').value.trim();
    if (id) {
      const target = state.sizes.find((s) => s.id === id);
      if (target) {
        target.label = label;
        target.value = value;
        target.note = note;
      }
    } else {
      state.sizes.push({ id: `sz-${Date.now()}`, label, value, note });
    }
    persistState();
    document.getElementById('size-modal').classList.add('hidden');
    renderSizingAndOutfits();
    refreshIcons();
    showToast('Sizing profile updated');
  });

  // Outfit Builder
  ['outfit-top', 'outfit-bottom', 'outfit-shoes'].forEach((id) => {
    document.getElementById(id).addEventListener('change', updateOutfitPreview);
  });

  document.getElementById('btn-randomize-outfit').addEventListener('click', () => {
    ['outfit-top', 'outfit-bottom', 'outfit-shoes'].forEach((id) => {
      const sel = document.getElementById(id);
      if (sel.options.length > 0 && sel.options[0].value !== '') {
        sel.selectedIndex = Math.floor(Math.random() * sel.options.length);
      }
    });
    updateOutfitPreview();
  });

  document.getElementById('btn-wear-current-outfit').addEventListener('click', () => {
    wearOutfitPieces([
      document.getElementById('outfit-top').value,
      document.getElementById('outfit-bottom').value,
      document.getElementById('outfit-shoes').value,
    ], 'current studio pairing');
  });

  document.getElementById('btn-save-outfit').addEventListener('click', () => {
    const topId = document.getElementById('outfit-top').value;
    const bottomId = document.getElementById('outfit-bottom').value;
    const shoesId = document.getElementById('outfit-shoes').value;
    if (!topId && !bottomId && !shoesId) {
      showToast('Add pieces to your closet before saving an outfit');
      return;
    }
    const nameInput = document.getElementById('outfit-name-input');
    const name = nameInput.value.trim() || `Saved Pairing #${state.outfits.length + 1}`;
    state.outfits.unshift({
      id: `outfit-${Date.now()}`,
      name,
      topId,
      bottomId,
      shoesId,
    });
    nameInput.value = '';
    persistState();
    renderSizingAndOutfits();
    refreshIcons();
    showToast(`Saved "${name}"`);
  });

  document.getElementById('saved-outfits-list').addEventListener('click', (e) => {
    const btn = e.target.closest('button[data-action]');
    if (!btn) return;
    const outfit = state.outfits.find((o) => o.id === btn.dataset.id);
    if (!outfit) return;

    if (btn.dataset.action === 'delete-outfit') {
      state.outfits = state.outfits.filter((o) => o.id !== outfit.id);
      persistState();
      renderSizingAndOutfits();
      refreshIcons();
      showToast('Outfit removed');
    } else if (btn.dataset.action === 'wear-outfit') {
      wearOutfitPieces([outfit.topId, outfit.bottomId, outfit.shoesId], `"${outfit.name}"`);
    } else if (btn.dataset.action === 'load-outfit') {
      if (outfit.topId) document.getElementById('outfit-top').value = outfit.topId;
      if (outfit.bottomId) document.getElementById('outfit-bottom').value = outfit.bottomId;
      if (outfit.shoesId) document.getElementById('outfit-shoes').value = outfit.shoesId;
      updateOutfitPreview();
      showToast(`Loaded "${outfit.name}" into Studio`);
    }
  });

  // Import / Export / Vault Modal
  const ioModal = document.getElementById('io-modal');
  document.getElementById('btn-import-export').addEventListener('click', () => ioModal.classList.remove('hidden'));
  document.getElementById('btn-close-io-modal').addEventListener('click', () => ioModal.classList.add('hidden'));
  ioModal.addEventListener('click', (e) => {
    if (e.target.id === 'io-modal') ioModal.classList.add('hidden');
  });

  document.getElementById('btn-reveal-vault').addEventListener('click', async () => {
    const ok = await revealVaultInFinder();
    if (!ok) showToast('Finder integration is active inside the macOS desktop app');
  });

  document.getElementById('btn-export-json').addEventListener('click', async () => {
    const fullBackup = {
      version: 2,
      app: 'Wardrobe Atelier',
      exportedAt: new Date().toISOString(),
      items: state.items,
      sizes: state.sizes,
      outfits: state.outfits,
    };
    const saved = await exportFile({
      defaultFilename: `wardrobe_atelier_backup_${new Date().toISOString().slice(0, 10)}.json`,
      content: JSON.stringify(fullBackup, null, 2),
      mimeType: 'application/json',
      filterName: 'Wardrobe Atelier JSON Backup',
      extensions: ['json'],
    });
    if (saved) showToast('Exported full Wardrobe Atelier backup (.json)');
  });

  document.getElementById('btn-export-csv').addEventListener('click', async () => {
    const cols = ['name', 'brand', 'category', 'size', 'color', 'status', 'season', 'price', 'currency', 'wears', 'lastWorn', 'notes'];
    const rows = [cols.join(',')].concat(state.items.map((it) =>
      cols.map((c) => `"${String(it[c] ?? '').replace(/"/g, '""')}"`).join(',')
    ));
    const saved = await exportFile({
      defaultFilename: `wardrobe_atelier_items_${new Date().toISOString().slice(0, 10)}.csv`,
      content: rows.join('\n'),
      mimeType: 'text/csv',
      filterName: 'CSV Spreadsheet',
      extensions: ['csv'],
    });
    if (saved) showToast('Exported wardrobe spreadsheet (.csv)');
  });

  document.getElementById('btn-import-file').addEventListener('click', async () => {
    const picked = await pickAndReadImportFile();
    if (!picked) return;
    if (parseAndImportContent(picked.content)) {
      ioModal.classList.add('hidden');
    }
  });

  document.getElementById('btn-run-import').addEventListener('click', () => {
    const raw = document.getElementById('import-json-text').value.trim();
    if (!raw) {
      showToast('Paste JSON or CSV rows to import');
      return;
    }
    if (parseAndImportContent(raw)) {
      document.getElementById('import-json-text').value = '';
      ioModal.classList.add('hidden');
    }
  });

  document.getElementById('btn-load-demo').addEventListener('click', loadDemoSampleCloset);
  document.getElementById('btn-clear-wardrobe').addEventListener('click', clearEntireWardrobe);
}

async function bootstrap() {
  try {
    const loaded = await loadWardrobeData();
    if (loaded && typeof loaded === 'object') {
      if (Array.isArray(loaded.items)) state.items = loaded.items.map(hydrateItem);
      if (Array.isArray(loaded.sizes)) state.sizes = loaded.sizes;
      if (Array.isArray(loaded.outfits)) state.outfits = loaded.outfits;
    }
  } catch (err) {
    console.error('Vault initialization error:', err);
  }

  const vaultPath = await getVaultLocationLabel();
  document.getElementById('vault-path-display').textContent = vaultPath;
  if (isTauriDesktop()) {
    document.getElementById('vault-status-text').textContent = 'macOS Local Vault';
    document.getElementById('btn-reveal-vault').classList.remove('hidden');
  }

  bindEvents();
  renderAll();
}

bootstrap();
