import React, { useEffect, useState } from 'react';
import { motion } from 'framer-motion';
import { ChevronLeft, TrendingUp, TrendingDown, Minus, Info, ExternalLink } from 'lucide-react';
import { useAppStore } from '../store/useAppStore';
import { supabase } from '../lib/supabase';
import { translations } from '../utils/translations';

interface MarketItem {
  id: string;
  crop_name: string;
  price_per_measure: number | string;
  measure_unit: string | null;
  market_name: string;
  trend: 'up' | 'down' | 'stable';
  change_percent: number;
  insight: string | null;
  source_name: string;
  source_url: string | null;
  observed_at: string;
}

const TrendIcon = ({ trend }: { trend: 'up' | 'down' | 'stable' }) => {
  if (trend === 'up') return <TrendingUp size={14} style={{ color: '#4ADE80' }} />;
  if (trend === 'down') return <TrendingDown size={14} style={{ color: '#F87171' }} />;
  return <Minus size={14} style={{ color: 'var(--slate-400)' }} />;
};

const translateCrop = (name: string, lang: 'ha' | 'en') => {
  if (lang === 'en') return name;
  const map: Record<string, string> = {
    Maize: 'Masara',
    Millet: 'Gero',
    Sorghum: 'Dawa',
    Cowpea: 'Wake',
    Rice: 'Shinkafa',
    Groundnut: 'Gyada',
    Tomato: 'Tumatir',
    Wheat: 'Alkama',
    Sesame: 'Ridi',
  };
  return map[name] || name;
};

function safeSourceUrl(value: string | null): string | null {
  if (!value) return null;
  try {
    const url = new URL(value);
    return url.protocol === 'https:' || url.protocol === 'http:' ? url.toString() : null;
  } catch {
    return null;
  }
}

export const MarketScreen: React.FC = () => {
  const { lang, setScreen } = useAppStore();
  const t = translations[lang];
  const isHa = lang === 'ha';
  const [market, setMarket] = useState<MarketItem[]>([]);
  const [loading, setLoading] = useState(true);
  const [loadError, setLoadError] = useState(false);

  useEffect(() => {
    let active = true;
    const load = async () => {
      const { data, error } = await supabase
        .from('market_intelligence')
        .select('id,crop_name,price_per_measure,measure_unit,market_name,trend,change_percent,insight,source_name,source_url,observed_at')
        .not('source_name', 'is', null)
        .not('observed_at', 'is', null)
        .order('observed_at', { ascending: false });

      if (!active) return;
      if (error) {
        setLoadError(true);
      } else if (data) {
        setMarket(data as MarketItem[]);
      }
      setLoading(false);
    };
    void load();
    return () => { active = false; };
  }, []);

  const copy = isHa ? {
    provenance: 'Farashin da aka nuna suna da tushe da ranar tattarawa.',
    empty: 'Babu bayanan farashi da aka tabbatar a yanzu.',
    emptyHelp: 'Za a nuna farashi ne idan an rubuta tushensa da ranar da aka tattara shi.',
    loadError: 'Ba a iya loda bayanan kasuwa ba. A sake gwadawa daga baya.',
    source: 'Tushe',
    observed: 'An tattara',
    unit: 'Ma’auni',
    unknown: 'Ba a sani ba',
  } : {
    provenance: 'Prices are shown only when a source and observation date are recorded.',
    empty: 'No source-verified market prices are available yet.',
    emptyHelp: 'Prices will appear when their source and observation date have been recorded.',
    loadError: 'Market information could not be loaded. Please try again later.',
    source: 'Source',
    observed: 'Observed',
    unit: 'Unit',
    unknown: 'Not provided',
  };

  return (
    <div style={{ display: 'flex', flexDirection: 'column', minHeight: '100%', background: 'var(--surface-0)', paddingBottom: 24 }}>
      <header style={{
        display: 'flex', alignItems: 'center', gap: 12,
        padding: '24px 16px 14px', borderBottom: '1px solid var(--border)',
        position: 'sticky', top: 0, zIndex: 10,
        background: 'var(--surface-glass)', backdropFilter: 'blur(12px)', WebkitBackdropFilter: 'blur(12px)',
      }}>
        <button onClick={() => setScreen('dashboard')} className="btn-icon" style={{ width: 40, height: 40, background: 'var(--surface-2)' }} aria-label={isHa ? 'Koma baya' : 'Go back'}>
          <ChevronLeft size={20} />
        </button>
        <div>
          <h1 style={{ fontFamily: 'var(--font-display)', fontSize: 20, fontWeight: 800, color: 'var(--text-primary)' }}>
            {t.marketIntel}
          </h1>
          <p style={{ fontFamily: 'var(--font-mono)', fontSize: 10, color: 'var(--text-muted)', letterSpacing: '0.06em', textTransform: 'uppercase' }}>
            {isHa ? 'Bayanan kasuwa masu tushe' : 'Source-verified market data'}
          </p>
        </div>
      </header>

      <div style={{ padding: '20px 16px', flex: 1 }}>
        <p style={{ color: 'var(--text-secondary)', fontSize: 13, lineHeight: 1.6, marginBottom: 20 }}>
          {copy.provenance}
        </p>

        <h2 style={{ fontFamily: 'var(--font-display)', fontSize: 18, fontWeight: 700, color: 'var(--text-primary)', marginBottom: 12 }}>
          {t.allCrops}
        </h2>

        <div className="card" style={{ overflow: 'hidden' }}>
          {loading ? (
            <div style={{ padding: 16 }}>
              {[1, 2, 3].map(i => <div key={i} className="skeleton" style={{ height: 64, marginBottom: 12, borderRadius: 8 }} />)}
            </div>
          ) : loadError ? (
            <p role="alert" style={{ padding: 20, color: 'var(--text-secondary)', fontSize: 13 }}>{copy.loadError}</p>
          ) : market.length === 0 ? (
            <div style={{ padding: 24, textAlign: 'center' }}>
              <Info size={24} style={{ color: 'var(--text-muted)', margin: '0 auto 12px' }} />
              <p style={{ color: 'var(--text-primary)', fontWeight: 700, marginBottom: 6 }}>{copy.empty}</p>
              <p style={{ color: 'var(--text-secondary)', fontSize: 13, lineHeight: 1.5 }}>{copy.emptyHelp}</p>
            </div>
          ) : (
            market.map((item, index) => {
              const sourceUrl = safeSourceUrl(item.source_url);
              const observedDate = new Date(item.observed_at);
              const observedLabel = Number.isNaN(observedDate.getTime())
                ? copy.unknown
                : observedDate.toLocaleString(isHa ? 'ha-NG' : 'en-NG');
              const price = Number(item.price_per_measure);
              return (
                <motion.div
                  key={item.id}
                  initial={{ opacity: 0, y: 8 }}
                  animate={{ opacity: 1, y: 0 }}
                  transition={{ delay: index * 0.04 }}
                  style={{ padding: 16, borderBottom: index < market.length - 1 ? '1px solid var(--border)' : 'none' }}
                >
                  <div style={{ display: 'flex', alignItems: 'flex-start', justifyContent: 'space-between', gap: 12, marginBottom: 8 }}>
                    <div>
                      <p style={{ color: 'var(--text-primary)', fontWeight: 700 }}>{translateCrop(item.crop_name, lang)}</p>
                      <p style={{ color: 'var(--text-muted)', fontSize: 12, marginTop: 3 }}>{item.market_name}</p>
                    </div>
                    <div style={{ textAlign: 'right' }}>
                      <p style={{ color: 'var(--text-primary)', fontWeight: 800, fontSize: 16 }}>
                        {Number.isFinite(price) ? `₦${price.toLocaleString()}` : '—'}
                      </p>
                      <p style={{ color: 'var(--text-muted)', fontSize: 11, marginTop: 2 }}>{item.measure_unit || copy.unknown}</p>
                    </div>
                  </div>

                  <div style={{ display: 'flex', alignItems: 'center', gap: 6, marginBottom: 8, color: 'var(--text-secondary)', fontSize: 12 }}>
                    <TrendIcon trend={item.trend} />
                    <span>{item.change_percent > 0 ? '+' : ''}{item.change_percent}%</span>
                    <span>·</span>
                    <span>{copy.observed}: {observedLabel}</span>
                  </div>

                  <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between', gap: 8, padding: '8px 10px', background: 'var(--surface-2)', borderRadius: 8 }}>
                    <span style={{ color: 'var(--text-secondary)', fontSize: 12 }}>
                      {copy.source}: {item.source_name || copy.unknown}
                    </span>
                    {sourceUrl && (
                      <a href={sourceUrl} target="_blank" rel="noopener noreferrer" aria-label={isHa ? 'Buɗe tushen bayanai' : 'Open data source'} style={{ color: 'var(--brand-primary)', display: 'inline-flex', alignItems: 'center', gap: 4, fontSize: 12 }}>
                        <ExternalLink size={13} />
                      </a>
                    )}
                  </div>

                  {item.insight && (
                    <p style={{ color: 'var(--text-secondary)', fontSize: 12, lineHeight: 1.5, marginTop: 10 }}>{item.insight}</p>
                  )}
                </motion.div>
              );
            })
          )}
        </div>
      </div>
    </div>
  );
};
