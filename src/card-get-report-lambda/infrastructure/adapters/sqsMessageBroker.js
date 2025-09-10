const { SQSClient, SendMessageCommand } = require("@aws-sdk/client-sqs");

const sqsClient = new SQSClient({});
const QUEUE_URL = process.env.NOTIFICATION_QUEUE_URL;

class SQSMessageBroker {
  async sendMessage(message) {
    const command = new SendMessageCommand({
      QueueUrl: QUEUE_URL,
      MessageBody: JSON.stringify(message),
    });
    return sqsClient.send(command);
  }
}
module.exports = SQSMessageBroker;