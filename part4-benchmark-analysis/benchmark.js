// Fixed-rate k6 test. Normally started by run_benchmarks.sh.
//   k6 run -e TARGET_URL=http://IP:80 -e SCENARIO=cdr -e RATE=100 -e DURATION=60 benchmark.js
//
// Why not loadtest.js for the main comparison?
//  - Fixed arrival rate: both setups get exactly the same load, even if one is slower.
//  - No GET /stats: it scans the whole table, so it slows down as CDRs pile up.
import http from 'k6/http';
import { check } from 'k6';

const URL = __ENV.TARGET_URL;
const SCENARIO = __ENV.SCENARIO || 'cdr';
const RATE = Number(__ENV.RATE || 50);
const DURATION = Number(__ENV.DURATION || 60);
const RAMP = __ENV.RAMP === '1'; // used by the HPA test

const common = { preAllocatedVUs: Math.max(20, RATE), maxVUs: Math.max(100, RATE * 4) };
const load = RAMP
  ? {
      executor: 'ramping-arrival-rate', startRate: 10, timeUnit: '1s', ...common,
      stages: [
        { duration: '30s', target: 10 },
        { duration: '60s', target: RATE },
        { duration: `${DURATION}s`, target: RATE },
        { duration: '30s', target: 10 },
      ],
    }
  : { executor: 'constant-arrival-rate', rate: RATE, timeUnit: '1s', duration: `${DURATION}s`, ...common };

export const options = {
  scenarios: { main: load },
  summaryTrendStats: ['avg', 'med', 'p(95)', 'p(99)', 'max'],
};

function cdr() {
  const type = ['VOICE', 'SMS', 'DATA'][Math.floor(Math.random() * 3)];
  return JSON.stringify({
    subscriber_id: `20801${Math.floor(1e9 + Math.random() * 9e9)}`,
    service_type: type,
    slice_sst: type === 'DATA' ? 2 : 1,
    duration_sec: type === 'VOICE' ? Math.floor(Math.random() * 300) + 10 : 0,
    data_volume_mb: type === 'DATA' ? Number((Math.random() * 250).toFixed(2)) : 0,
    sms_status: type === 'SMS' ? 'DELIVERED' : null,
  });
}

export default function () {
  if (SCENARIO === 'cdr') {
    const r = http.post(`${URL}/cdr`, cdr(), { headers: { 'Content-Type': 'application/json' } });
    check(r, { 'status 201': (x) => x.status === 201 });
  } else {
    const r = http.get(`${URL}/openapi.json`);
    check(r, { 'status 200': (x) => x.status === 200 });
  }
}

export function handleSummary(data) {
  const m = data.metrics;
  const v = (name, key) => (m[name] && m[name].values[key] !== undefined ? m[name].values[key] : 0);
  const out = {
    target: __ENV.TARGET || '', scenario: SCENARIO, rate: RATE, run: Number(__ENV.RUN || 1),
    requests: v('http_reqs', 'count'), throughput_rps: v('http_reqs', 'rate'),
    error_pct: 100 * v('http_req_failed', 'rate'), dropped: v('dropped_iterations', 'count'),
    med_ms: v('http_req_duration', 'med'), p95_ms: v('http_req_duration', 'p(95)'),
    p99_ms: v('http_req_duration', 'p(99)'), max_ms: v('http_req_duration', 'max'),
  };
  const line = `  p95 ${out.p95_ms.toFixed(1)} ms | p99 ${out.p99_ms.toFixed(1)} ms | ` +
    `${out.throughput_rps.toFixed(1)} req/s | errors ${out.error_pct.toFixed(2)}% | dropped ${out.dropped}\n`;
  const files = { stdout: line };
  if (__ENV.OUT) files[__ENV.OUT] = JSON.stringify(out, null, 2);
  return files;
}
