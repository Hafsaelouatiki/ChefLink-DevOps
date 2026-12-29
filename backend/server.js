const express = require('express');
const cors = require('cors');
const fs = require('node:fs');
const https = require('node:https');

const app = express();
const PORT = 5000;

app.use(cors());
app.use(express.json());

const apiRoutes = require('./routes/api');
const { migratePasswords } = require('./utils/db');

migratePasswords();
app.use('/api', apiRoutes);

if (process.env.TLS_ENABLED === 'true') {
  const options = {
    key: fs.readFileSync(
      process.env.TLS_KEY_PATH || '/etc/cheflink/tls/tls.key'
    ),
    cert: fs.readFileSync(
      process.env.TLS_CERT_PATH || '/etc/cheflink/tls/tls.crt'
    ),
    minVersion: 'TLSv1.2'
  };

  https.createServer(options, app).listen(PORT, () => {
    console.log(`HTTPS server listening on port ${PORT}`);
  });
} else {
  app.listen(PORT, () => {
    console.log(`HTTP server listening on port ${PORT}`);
  });
}
