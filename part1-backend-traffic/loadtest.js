import http from 'k6/http';
import { check, sleep } from 'k6';

// URL configurabile da riga di comando:
// k6 run -e TARGET_URL=http://<IP_VNF>:80 loadtest.js
const BASE_URL = __ENV.TARGET_URL || 'http://localhost:8001';

export const options = {
  stages: [
    { duration: '15s', target: 10 }, // Warm-up: 10 utenti virtuali
    { duration: '30s', target: 50 }, // Picco di carico (utile per test HPA su K3s)
    { duration: '15s', target: 10 }, // Ritorno a regime
    { duration: '10s', target: 0 },  // Cool-down
  ],
  thresholds: {
    http_req_failed: ['rate<0.01'],   // Meno dell'1% di errori
    http_req_duration: ['p(95)<500'], // 95% delle richieste sotto i 500ms
  },
};

function buildRandomCDR() {
  const types = ['VOICE', 'SMS', 'DATA'];
  const type = types[Math.floor(Math.random() * types.length)];
  const supi = `20801${Math.floor(1000000000 + Math.random() * 9000000000)}`;

  return JSON.stringify({
    subscriber_id: supi,
    service_type: type,
    slice_sst: type === 'DATA' ? 2 : 1,
    duration_sec: type === 'VOICE' ? Math.floor(Math.random() * 300) + 10 : 0,
    data_volume_mb: type === 'DATA' ? Number((Math.random() * 250).toFixed(2)) : 0.0,
    sms_status: type === 'SMS' ? 'DELIVERED' : null,
  });
}

export default function () {
  const params = {
    headers: { 'Content-Type': 'application/json' },
  };

  // 80% invio nuovi CDR (POST /cdr), 20% consultazione analytics (GET /stats)
  if (Math.random() < 0.8) {
    const res = http.post(`${BASE_URL}/cdr`, buildRandomCDR(), params);
    check(res, {
      'POST /cdr status is 201': (r) => r.status === 201,
    });
  } else {
    const res = http.get(`${BASE_URL}/stats`);
    check(res, {
      'GET /stats status is 200': (r) => r.status === 200,
    });
  }

  sleep(0.1);
}
