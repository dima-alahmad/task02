import {
  Body,
  Controller,
  Param,
  ParseIntPipe,
  Post,
  Req,
  UseGuards,
} from '@nestjs/common';
import type { Request } from 'express';
import { JwtAuthGuard } from '../auth/guards/jwt-auth.guard.js';
import { RolesGuard } from '../auth/guards/roles.guard.js';
import { Roles } from '../auth/decorators/roles.decorator.js';
import { Public } from '../auth/decorators/public.decorator.js';
import {
  AssignEmployeeDto,
  CloseDayDto,
  CreateEmployeeDto,
  TakeTicketDto,
  WindowActionDto,
} from './queue.dto.js';
import type { JwtUser } from './queue.dto.js';
import { QueueService } from './queue.service.js';

type AuthRequest = Request & { user: JwtUser };

@Controller('queue')
@UseGuards(JwtAuthGuard, RolesGuard)
export class QueueController {
  constructor(private readonly queueService: QueueService) {}

  @Public()
  @Post('tickets')
  takeTicket(@Body() dto: TakeTicketDto) {
    return this.queueService.takeTicket(dto.serviceId, dto.nationalId);
  }

  @Roles('employee')
  @Post('windows/:windowId/call-next')
  callNext(
    @Param('windowId', ParseIntPipe) windowId: number,
    @Req() req: AuthRequest,
  ) {
    return this.queueService.callNextTicket(windowId, req.user);
  }

  @Roles('employee')
  @Post('tickets/:ticketId/complete')
  complete(
    @Param('ticketId', ParseIntPipe) ticketId: number,
    @Body() dto: WindowActionDto,
    @Req() req: AuthRequest,
  ) {
    return this.queueService.completeTicket(ticketId, dto.windowId, req.user);
  }

  @Roles('employee')
  @Post('tickets/:ticketId/no-show')
  noShow(
    @Param('ticketId', ParseIntPipe) ticketId: number,
    @Body() dto: WindowActionDto,
    @Req() req: AuthRequest,
  ) {
    return this.queueService.markNoShow(ticketId, dto.windowId, req.user);
  }

  @Roles('admin')
  @Post('close-day')
  closeDay(@Body() dto: CloseDayDto, @Req() req: AuthRequest) {
    return this.queueService.closeDayTickets(req.user, dto.date);
  }

  @Roles('admin')
  @Post('employees')
  createEmployee(@Body() dto: CreateEmployeeDto, @Req() req: AuthRequest) {
    return this.queueService.createEmployee(req.user, dto);
  }

  @Roles('admin')
  @Post('employees/assign-window')
  assignEmployeeWindow(
    @Body() dto: AssignEmployeeDto,
    @Req() req: AuthRequest,
  ) {
    return this.queueService.assignEmployeeWindow(req.user, dto);
  }
}
