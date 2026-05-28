const http = require('http');

const options = {
  host: 'localhost',
  port: Number(process.env.APP_PORT) || 3000,
  path: '/ready',
  timeout: 3000,
};

const req = http.request(options, (res) => {
  process.exit(res.statusCode === 200 ? 0 : 1);
});

req.on('error', () => process.exit(1));
req.on('timeout', () => { req.destroy(); process.exit(1); });
req.end();
