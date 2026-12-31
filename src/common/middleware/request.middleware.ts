import { randomUUID } from 'node:crypto';
import { Logger } from '@nestjs/common';
import type { NextFunction, Request, Response } from 'express';
import { runWithRequestId } from '../request-context.js';

const VALID_REQUEST_ID_PATTERN = /^[A-Za-z0-9._:-]{1,100}$/;
const requestTraceLogger = new Logger('RequestTraceMiddleware');

function isValidCorrelationId(value: unknown): value is string {
  return typeof value === 'string' && VALID_REQUEST_ID_PATTERN.test(value);
}

function buildInvalidHeaderPayload(
  req: Request,
  requestId: string,
  message: string,
) {
  return {
    success: false,
    statusCode: 400,
    requestId,
    errorCode: 'INVALID_REQUEST_ID',
    timestamp: new Date().toISOString(),
    path: req.path ?? req.originalUrl,
    message,
  };
}

export function requestMiddleware(
  req: Request,
  res: Response,
  next: NextFunction,
) {
  const incomingId = req.headers['x-request-id'];
  const headerIsValid = isValidCorrelationId(incomingId);
  const resolvedRequestId = headerIsValid ? incomingId : randomUUID();

  req.headers['x-request-id'] = resolvedRequestId;

  if (!res.headersSent) {
    res.setHeader('X-Request-ID', resolvedRequestId);
  }

  if (incomingId !== undefined && !headerIsValid) {
    const errorMessage = 'Invalid x-request-id header';
    requestTraceLogger.warn(
      `[${resolvedRequestId}] ${req.method} ${req.path ?? req.originalUrl} -> 400: ${errorMessage}`,
    );
    res
      .status(400)
      .json(buildInvalidHeaderPayload(req, resolvedRequestId, errorMessage));
    return;
  }

  runWithRequestId(resolvedRequestId, () => {
    next();
  });
}
