import { Body, Controller, HttpCode, HttpStatus, Post } from '@nestjs/common';
import { NewOrderDTO, PostOrderDTO } from './dto/order.dto';
import { OrderService } from './order.service';
import { JoiPipe } from 'nestjs-joi';

@Controller('order')
export class OrderController {
  constructor(private orderService: OrderService) {}

  @Post()
  @HttpCode(HttpStatus.OK)
  async postOrder(@Body(JoiPipe) body: PostOrderDTO): Promise<NewOrderDTO> {
    const orders = await this.orderService.newOrders(body.tickets);
    return <NewOrderDTO>{
      total: orders.length,
      items: orders,
    };
  }
}
