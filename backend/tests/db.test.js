const { test, after } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');

const dataDir = fs.mkdtempSync(
    path.join(os.tmpdir(), 'cheflink-test-')
);

process.env.DATA_DIR = dataDir;

const db = require('../utils/db');

after(() => {
    fs.rmSync(dataDir, { recursive: true, force: true });
});

test('Create user', () => {
    const user = db.createUser('chef@example.com', 'Demo123', 'Chef Test');
    assert.equal(user.name, 'Chef Test');
});

test('Find user', () => {
    assert.equal(db.findUserByEmail('chef@example.com').name, 'Chef Test');
});

test('Create post', () => {
    db.createPost({ title: 'Recette test' });
    assert.equal(db.getPosts().length, 1);
});

test('Like post', () => {
    const post = db.getPosts()[0];
    const result = db.togglePostLike(post.id, 'chef@example.com');
    assert.equal(result.updatedPost.likes, 1);
});

test('Delete post', () => {
    const post = db.getPosts()[0];
    assert.equal(db.deletePost(post.id), true);
});

test('Create notification', () => {
    db.createNotification({
        userEmail: 'chef@example.com',
        message: 'Test'
    });
    assert.equal(db.getNotificationsForUser('chef@example.com').length, 1);
});
