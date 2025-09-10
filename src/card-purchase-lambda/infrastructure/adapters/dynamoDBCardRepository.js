const { DynamoDBClient } = require("@aws-sdk/client-dynamodb");
const { DynamoDBDocumentClient, GetCommand, UpdateCommand } = require("@aws-sdk/lib-dynamodb");
const CardRepository = require("../../application/ports/cardRepository");

const client = new DynamoDBClient({});
const docClient = DynamoDBDocumentClient.from(client);
const TABLE_NAME = process.env.CARD_TABLE_NAME;

class DynamoDBCardRepository extends CardRepository {
  async findById(cardId) {
    const command = new GetCommand({
      TableName: TABLE_NAME,
      Key: { uuid: cardId },
    });
    const result = await docClient.send(command);
    return result.Item;
  }

  async updateBalance(cardId, newBalance) {
    const command = new UpdateCommand({
      TableName: TABLE_NAME,
      Key: { uuid: cardId },
      UpdateExpression: "set balance = :b",
      ExpressionAttributeValues: {
        ":b": newBalance,
      },
      ReturnValues: "UPDATED_NEW",
    });
    return docClient.send(command);
  }
}

module.exports = DynamoDBCardRepository;