const { test, after } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const crypto = require('node:crypto');
const express = require('express');

const dataDir = fs.mkdtempSync(
    path.join(os.tmpdir(), 'cheflink-security-')
);

process.env.DATA_DIR = dataDir;

const db = require('../utils/db');
const routes = require('../routes/api');

const email = 'security@example.com';
const password = crypto.randomBytes(16).toString('hex');

after(() => {
    fs.rmSync(dataDir, { recursive: true, force: true });
});

test('Password is securely hashed', () => {
    db.createUser(email, password, 'Security Test');

    const user = db.findUserByEmail(email);

    assert.notEqual(user.password, password);
    assert.match(user.password, /^\$2[aby]\$/);
    assert.equal(db.verifyPassword(password, user.password), true);
});

test('Incorrect password is rejected', () => {
    const user = db.findUserByEmail(email);

    assert.equal(
        db.verifyPassword(password + 'wrong', user.password),
        false
    );
});

test('API does not expose passwords', async () => {
    const app = express();
    app.use(express.json());
    app.use('/api', routes);

    const server = app.listen(0, '127.0.0.1');

    try {
        await new Promise(resolve => {
            server.once('listening', resolve);
        });

        const port = server.address().port;
        const response = await fetch(
            `http://127.0.0.1:${port}/api/search`
        );

        assert.equal(response.status, 200);

        const data = await response.json();

        assert.ok(data.chefs.length > 0);

        for (const chef of data.chefs) {
            assert.equal(Object.hasOwn(chef, 'password'), false);
        }
    } finally {
        await new Promise(resolve => server.close(resolve));
    }
});

test('Login rate limiting returns HTTP 429', async () => {
    const app = express();
    app.use(express.json());
    app.use('/api', routes);

    const server = app.listen(0, '127.0.0.1');

    try {
        await new Promise(resolve => {
            server.once('listening', resolve);
        });

        const url = `http://127.0.0.1:${server.address().port}/api/login`;

        for (let i = 1; i <= 11; i++) {
            const response = await fetch(url, {
                method: 'POST',
                headers: {
                    'Content-Type': 'application/json'
                },
                body: JSON.stringify({
                    email,
                    password: password + 'wrong'
                })
            });

            console.log(`Attempt ${i}: HTTP ${response.status}`);

            if (i <= 10) {
                assert.equal(response.status, 401);
            } else {
                assert.equal(response.status, 429);
            }
        }
    } finally {
        await new Promise(resolve => server.close(resolve));
    }
});
