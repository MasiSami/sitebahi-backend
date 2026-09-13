"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
exports.authenticate = authenticate;
exports.optionalAuth = optionalAuth;
exports.requireAdmin = requireAdmin;
const jwt_1 = require("../lib/jwt");
function authenticate(req, res, next) {
    const authHeader = req.headers.authorization;
    if (!authHeader?.startsWith('Bearer ')) {
        return res.status(401).json({ ok: false, error: 'No token provided' });
    }
    const token = authHeader.substring(7);
    const payload = (0, jwt_1.verifyJwt)(token);
    if (!payload) {
        return res.status(401).json({ ok: false, error: 'Invalid or expired token' });
    }
    req.user = payload;
    next();
}
function optionalAuth(req, res, next) {
    const authHeader = req.headers.authorization;
    if (authHeader?.startsWith('Bearer ')) {
        const token = authHeader.substring(7);
        const payload = (0, jwt_1.verifyJwt)(token);
        if (payload)
            req.user = payload;
    }
    next();
}
function requireAdmin(req, res, next) {
    // Admin check - in production, verify user has admin role from database
    if (req.user)
        return next();
    return res.status(403).json({ ok: false, error: 'Admin access required' });
}
