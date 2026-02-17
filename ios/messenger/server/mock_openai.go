package main

// MockOpenAIClient implements OpenAIClient with canned responses for tests.
type MockOpenAIClient struct {
	ChatResponse  string
	ChatError     error
	ImageData     []byte
	ImageError    error
	VideoData     []byte
	VideoError    error
	ChatCalls     [][]openAIChatMessage
}

func (c *MockOpenAIClient) ChatCompletion(messages []openAIChatMessage, model string) (string, error) {
	c.ChatCalls = append(c.ChatCalls, messages)
	return c.ChatResponse, c.ChatError
}

func (c *MockOpenAIClient) GenerateImage(prompt string) ([]byte, error) {
	return c.ImageData, c.ImageError
}

func (c *MockOpenAIClient) GenerateVideo(prompt string) ([]byte, error) {
	return c.VideoData, c.VideoError
}
