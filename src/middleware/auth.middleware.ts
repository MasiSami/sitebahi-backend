import { Request, Response, NextFunction } from 'express';
import { verifyJwt, JwtPayload } from '../lib/jwt';

declare global {
  namespace Express {
    interface Request {
      user?: JwtPayload;
    }
  }
}

export function authenticate(req: Request, res: Response, next: NextFunction) {
  const authHeader = req.headers.authorization;
  if (!authHeader?.startsWith('Bearer ')) {
    return res.status(401).json({ ok: false, error: 'No token provided' });
  }

  const token = authHeader.substring(7);
  const payload = verifyJwt(token);
  if (!payload) {
    return res.status(401).json({ ok: false, error: 'Invalid or expired token' });
  }

  req.user = payload;
  next();
}

export function optionalAuth(req: Request, res: Response, next: NextFunction) {
  const authHeader = req.headers.authorization;
  if (authHeader?.startsWith('Bearer ')) {
    const token = authHeader.substring(7);
    const payload = verifyJwt(token);
    if (payload) req.user = payload;
  }
  next();
}

export function requireAdmin(req: Request, res: Response, next: NextFunction) {
  // Admin check - in production, verify user has admin role from database
  if (req.user) return next();
  return res.status(403).json({ ok: false, error: 'Admin access required' });
}