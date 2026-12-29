import Foundation

/// What people paste into their AI assistant, whichever one it is. The website shows the same words
/// (`backend/docs/home.html`), and a test compares them. Menus change, so where to click in each
/// product is in the guide on the server, not here.
public enum AgentPrompt {
    public static func text(server: URL) -> String {
        let host = server.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return """
        Connect to & again, the app where I take a photo a day, and help me with my photos.

        It has a remote MCP server: \(host)/api/mcp
        I sign in with Apple in my browser (OAuth). There is no key or password to give you.

        1. If you can add an MCP server yourself, add this one under the name and-again, and open the sign-in page for me.
        2. If you can't, guide me one step at a time: where in your settings do I add a custom MCP server or connector, and what do I enter? The steps for several assistants are at \(host)/api/agents.md. Tell me if I need a computer or a new chat for it. If you or my plan can't connect to it, say so.
        3. Once connected, list my tracks and ask me what I'd like: look at some photos, make a video, or add old ones.
        """
    }
}
