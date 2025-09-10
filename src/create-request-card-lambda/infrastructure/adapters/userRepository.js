const { DynamoDBClient } = require("@aws-sdk/client-dynamodb");
const { DynamoDBDocumentClient, QueryCommand } = require("@aws-sdk/lib-dynamodb");

const client = new DynamoDBClient({});
const docClient = DynamoDBDocumentClient.from(client);
const TABLE_NAME = process.env.USER_TABLE_NAME;

class UserRepository {
    async findById(userId) {
        const command = new QueryCommand({
            TableName: TABLE_NAME,
            KeyConditionExpression: "#uuid = :uid",
            ExpressionAttributeNames: { "#uuid": "uuid" },
            ExpressionAttributeValues: { ":uid": userId },
        });
        const response = await docClient.send(command);
        return response.Items[0];
    }
}
module.exports = UserRepository;