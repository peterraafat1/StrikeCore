--!strict
--[[
	Protocol.luau
	Names shared by Net/Server and Net/Client, so they always agree.

	Two RemoteEvents live in a Folder inside ReplicatedStorage:

	  Request  (client -> server)   FireServer(abilityId: string, aimDirection: Vector3, clientTime: number)
	  Feedback (server -> client)   FireClient(kind: string, abilityId: string, result: HitResult)

	`kind` is "Result" (the answer to a request, sent right away) or
	"Resolved" (the final result of an ability with a windup, sent when it lands).

	The client only ever sends INTENT: which ability, which direction, and the
	time (workspace:GetServerTimeNow()). The server never reads anything else.
]]

return table.freeze({
	FolderName = "StrikeCoreRemotes",
	RequestName = "Request",
	FeedbackName = "Feedback",

	KindResult = "Result",
	KindResolved = "Resolved",
})
