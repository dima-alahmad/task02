import { Injectable, UnauthorizedException } from '@nestjs/common';
import { JwtService } from '@nestjs/jwt';
import { PrismaService } from '../prisma/prisma.service.js';
import type { QueueRole } from './decorators/roles.decorator.js';
import { verifyPassword } from './password_hash.js';

const ACCESS_TOKEN_TTL_SECONDS = 15 * 60;

export type AccessTokenResponse = {
  accessToken: string;
  tokenType: 'Bearer';
  expiresIn: number;
};

type AppUserRow = {
  id: number;
  password_hash: string;
  role: string;
  employee_id: number | null;
  is_active: boolean;
};

function isQueueRole(role: string): role is QueueRole {
  return role === 'admin' || role === 'employee';
}

@Injectable()
export class AuthService {
  private readonly accessTokenSecret: string;

  constructor(
    private readonly jwtService: JwtService,
    private readonly prisma: PrismaService,
  ) {
    this.accessTokenSecret = process.env.JWT_ACCESS_SECRET ?? '';
    if (!this.accessTokenSecret) {
      throw new Error('JWT_ACCESS_SECRET must be configured');
    }
    if (Buffer.byteLength(this.accessTokenSecret, 'utf8') < 32) {
      throw new Error('JWT access secret must be at least 32 bytes');
    }
  }

  async login(
    username: string,
    password: string,
  ): Promise<AccessTokenResponse> {
    const rows = await this.prisma.$queryRaw<AppUserRow[]>`
      SELECT * FROM fn_get_user_for_login(${username})
    `;

    const account = rows[0];
    if (
      !account ||
      !account.is_active ||
      !(await verifyPassword(password, account.password_hash))
    ) {
      throw new UnauthorizedException('Invalid username or password');
    }
    if (!isQueueRole(account.role)) {
      throw new UnauthorizedException('Invalid account role');
    }

    const subject = String(account.id);
    const accessToken = this.jwtService.sign(
      {
        sub: subject,
        tokenUse: 'access',
      },
      {
        secret: this.accessTokenSecret,
        expiresIn: ACCESS_TOKEN_TTL_SECONDS,
        algorithm: 'HS256',
      },
    );

    return {
      accessToken,
      tokenType: 'Bearer',
      expiresIn: ACCESS_TOKEN_TTL_SECONDS,
    };
  }
}
