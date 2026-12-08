import * as Joi from 'joi';
import { getClassSchema, JoiSchema, JoiSchemaOptions } from 'nestjs-joi';

@JoiSchemaOptions({ allowUnknown: true })
export class PostOrderTicketDTO {
  @JoiSchema(Joi.string())
  time?: string;
  @JoiSchema(Joi.string())
  day?: string;
  @JoiSchema(Joi.string())
  daytime?: string;
  @JoiSchema(Joi.string().required())
  film: string;
  @JoiSchema(Joi.string().required())
  session: string;
  @JoiSchema(Joi.number().integer().min(1).required())
  row: number;
  @JoiSchema(Joi.number().integer().min(1).required())
  seat: number;
  @JoiSchema(Joi.number())
  price?: number;
}

export class PostOrderDTO {
  @JoiSchema(Joi.string().required())
  email: string;
  @JoiSchema(Joi.string().required())
  phone: string;
  @JoiSchema(
    Joi.array().items(getClassSchema(PostOrderTicketDTO)).min(1).required(),
  )
  tickets: PostOrderTicketDTO[];
}

export class NewOrderDTO {
  total: number;
  items: PostOrderTicketDTO[];
}
