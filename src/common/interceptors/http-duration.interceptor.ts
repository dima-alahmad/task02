import {
  CallHandler,
  ExecutionContext,
  Injectable,
  Logger,
  NestInterceptor,
} from '@nestjs/common';
import type { Request, Response } from 'express';
import { Observable, tap } from 'rxjs';
import { getRequestId } from '../request-context.js';

@Injectable()
export class HttpDurationInterceptor implements NestInterceptor {
  private readonly logger = new Logger(HttpDurationInterceptor.name);

  intercept(context: ExecutionContext, next: CallHandler): Observable<unknown> {
    const requestStartedAt = Date.now();
    const httpBinding = context.switchToHttp();
    const incomingRequest = httpBinding.getRequest<Request>();
    const outgoingResponse = httpBinding.getResponse<Response>();

    const httpMethod = incomingRequest.method;
    const requestTarget = incomingRequest.originalUrl ?? incomingRequest.url;

    return next.handle().pipe(
      tap({
        next: () => {
          const elapsedMs = Date.now() - requestStartedAt;
          const requestId = getRequestId();

          if (!outgoingResponse.headersSent) {
            outgoingResponse.setHeader('X-Response-Time', `${elapsedMs}ms`);
          }

          const prefix = requestId ? `[${requestId}] ` : '';
          this.logger.log(
            `${prefix}${httpMethod} ${requestTarget} -> ${outgoingResponse.statusCode} (${elapsedMs}ms)`,
          );
        },
      }),
    );
  }
}
