import {
  CallHandler,
  ExecutionContext,
  Injectable,
  NestInterceptor,
  StreamableFile,
} from '@nestjs/common';
import type { Response } from 'express';
import { map, Observable } from 'rxjs';
import { getRequestId } from '../request-context.js';

export interface EnvelopedResponse<T> {
  success: true;
  requestId?: string;
  data: T;
}

function shouldSkipEnvelope<T>(
  response: Response,
  payload: T | undefined,
): boolean {
  return (
    response.headersSent ||
    response.statusCode === 204 ||
    payload === undefined ||
    payload instanceof StreamableFile
  );
}

@Injectable()
export class ResponseEnvelopeInterceptor<T> implements NestInterceptor<
  T,
  EnvelopedResponse<T> | T
> {
  intercept(
    context: ExecutionContext,
    next: CallHandler<T>,
  ): Observable<EnvelopedResponse<T> | T> {
    const httpResponse = context.switchToHttp().getResponse<Response>();

    return next
      .handle()
      .pipe(map((body) => this.wrapPayload(httpResponse, body)));
  }

  private wrapPayload(
    response: Response,
    payload: T,
  ): EnvelopedResponse<T> | T {
    if (shouldSkipEnvelope(response, payload)) {
      return payload;
    }

    const requestId = getRequestId();

    return {
      success: true,
      ...(requestId ? { requestId } : {}),
      data: payload,
    };
  }
}
