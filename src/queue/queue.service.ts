import {
  BadRequestException,
  ForbiddenException,
  Injectable,
  NotFoundException,
  ConflictException,
} from '@nestjs/common';
import { PrismaService } from '../prisma/prisma.service.js';
import { hashPassword } from '../auth/password_hash.js';
import type {
  AssignEmployeeDto,
  CreateEmployeeDto,
  JwtUser,
} from './queue.dto.js';

export interface TicketRow {
  id: number;
  service_id: number;
  national_id: string;
  ticket_date: string;
  ticket_number: number;
  status: 'waiting' | 'called' | 'served' | 'no_show';
  window_id: number | null;
  created_at: Date;
  called_at: Date | null;
  finished_at: Date | null;
}

export interface CalledTicketRow {
  ticketId: number;
  ticketNumber: number;
  nationalId: string;
  status: 'called';
  calledAt: Date;
}

export interface TicketActionRow {
  ticketId: number;
  status: 'served' | 'no_show';
  finishedAt: Date;
}

interface RawCalledTicketRow {
  ticket_id: number;
  ticket_number: number;
  national_id: string;
  status: 'called';
  called_at: Date;
}

interface RawTicketActionRow {
  ticket_id: number;
  status: 'served' | 'no_show';
  finished_at: Date;
}

export interface CreatedEmployeeRow {
  employee_id: number;
  app_user_id: number;
  window_id: number;
}

export interface AssignedEmployeeWindowRow {
  employee_id: number;
  window_id: number;
}

type PrismaDatabaseError = Error & {
  code?: string;
  detail?: string;
  meta?: {
    code?: string;
    message?: string;
    driverAdapterError?: {
      cause?: {
        originalCode?: string;
        originalMessage?: string;
      };
    };
  };
};

function rethrowDatabaseError(error: unknown): never {
  const dbError = error as PrismaDatabaseError;
  const driverCause = dbError.meta?.driverAdapterError?.cause;
  const pgCode =
    driverCause?.originalCode ?? dbError.meta?.code ?? dbError.code;
  const message =
    driverCause?.originalMessage ??
    dbError.detail ??
    dbError.meta?.message ??
    dbError.message ??
    'Database operation failed';
  switch (pgCode) {
    case '23505':
      throw new ConflictException(message);
    case '42501':
      throw new ForbiddenException(message);
    case 'P0002':
      throw new NotFoundException(message);
    case '22023':
    case '22007':
    case '22P02':
    case '22003':
      throw new BadRequestException(message);
    default:
      throw error;
  }
}

@Injectable()
export class QueueService {
  constructor(private readonly prisma: PrismaService) {}

  async takeTicket(serviceId: number, nationalId: string): Promise<TicketRow> {
    try {
      const rows = await this.prisma.$queryRaw<TicketRow[]>`
        SELECT * FROM fn_take_ticket(${serviceId}, ${nationalId})
      `;
      if (!rows.length) {
        throw new NotFoundException('Ticket creation returned no record');
      }
      return rows[0];
    } catch (error) {
      rethrowDatabaseError(error);
    }
  }

  async callNextTicket(
    windowId: number,
    user: JwtUser,
  ): Promise<CalledTicketRow> {
    const employeeId = this.requireEmployeeId(user);
    try {
      const rows = await this.prisma.$queryRaw<RawCalledTicketRow[]>`
        SELECT * FROM fn_call_next_ticket(${windowId}, ${employeeId})
      `;
      if (!rows.length) {
        throw new NotFoundException('No waiting tickets for this service');
      }
      const row = rows[0];
      return {
        ticketId: row.ticket_id,
        ticketNumber: row.ticket_number,
        nationalId: row.national_id,
        status: row.status,
        calledAt: row.called_at,
      };
    } catch (error) {
      rethrowDatabaseError(error);
    }
  }

  async completeTicket(
    ticketId: number,
    windowId: number,
    user: JwtUser,
  ): Promise<TicketActionRow> {
    const employeeId = this.requireEmployeeId(user);
    try {
      const rows = await this.prisma.$queryRaw<RawTicketActionRow[]>`
        SELECT * FROM fn_complete_ticket(${ticketId}, ${windowId}, ${employeeId})
      `;
      if (!rows.length) {
        throw new NotFoundException('Ticket completion returned no record');
      }
      const row = rows[0];
      return {
        ticketId: row.ticket_id,
        status: row.status,
        finishedAt: row.finished_at,
      };
    } catch (error) {
      rethrowDatabaseError(error);
    }
  }

  async markNoShow(
    ticketId: number,
    windowId: number,
    user: JwtUser,
  ): Promise<TicketActionRow> {
    const employeeId = this.requireEmployeeId(user);
    try {
      const rows = await this.prisma.$queryRaw<RawTicketActionRow[]>`
        SELECT * FROM fn_mark_no_show(${ticketId}, ${windowId}, ${employeeId})
      `;
      if (!rows.length) {
        throw new NotFoundException('No-show update returned no record');
      }
      const row = rows[0];
      return {
        ticketId: row.ticket_id,
        status: row.status,
        finishedAt: row.finished_at,
      };
    } catch (error) {
      rethrowDatabaseError(error);
    }
  }

  async closeDayTickets(user: JwtUser, businessDate?: string) {
    if (user.role !== 'admin') {
      throw new ForbiddenException('Only admins can close the day');
    }
    const actorUserId = Number(user.sub);
    try {
      const rows = businessDate
        ? await this.prisma.$queryRaw<{ closed_count: number }[]>`
            SELECT * FROM fn_close_day_tickets(${actorUserId}, ${businessDate}::date)
          `
        : await this.prisma.$queryRaw<{ closed_count: number }[]>`
            SELECT * FROM fn_close_day_tickets(${actorUserId})
          `;
      return { closed_count: rows[0]?.closed_count ?? 0 };
    } catch (error) {
      rethrowDatabaseError(error);
    }
  }

  async createEmployee(user: JwtUser, dto: CreateEmployeeDto) {
    if (user.role !== 'admin') {
      throw new ForbiddenException('Only admins can create employees');
    }
    const passwordHash = await hashPassword(dto.password);
    try {
      const rows = dto.hireDate
        ? await this.prisma.$queryRaw<CreatedEmployeeRow[]>`
          SELECT * FROM fn_create_employee(
            ${Number(user.sub)},
            ${dto.name},
            ${dto.username},
            ${passwordHash},
            ${dto.serviceId},
            ${dto.hireDate}::date
          )
        `
        : await this.prisma.$queryRaw<CreatedEmployeeRow[]>`
          SELECT * FROM fn_create_employee(
            ${Number(user.sub)},
            ${dto.name},
            ${dto.username},
            ${passwordHash},
            ${dto.serviceId}
          )
        `;
      if (!rows.length) {
        throw new NotFoundException('Employee creation returned no record');
      }
      return rows[0];
    } catch (error) {
      rethrowDatabaseError(error);
    }
  }

  async assignEmployeeWindow(user: JwtUser, dto: AssignEmployeeDto) {
    if (user.role !== 'admin') {
      throw new ForbiddenException('Only admins can assign employees');
    }
    try {
      const rows = await this.prisma.$queryRaw<AssignedEmployeeWindowRow[]>`
        SELECT * FROM fn_assign_employee_window(
          ${Number(user.sub)},
          ${dto.employeeId},
          ${dto.serviceId}
        )
      `;
      if (!rows.length) {
        throw new NotFoundException('Employee assignment returned no record');
      }
      return rows[0];
    } catch (error) {
      rethrowDatabaseError(error);
    }
  }

  private requireEmployeeId(user: JwtUser): number {
    if (user.role !== 'employee' || !user.employeeId) {
      throw new ForbiddenException('A linked employee identity is required');
    }
    return user.employeeId;
  }
}
