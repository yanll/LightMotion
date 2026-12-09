#pragma once
#include <android/native_window.h>
#include <android/asset_manager.h>
#include <vulkan/vulkan.h>
#include <vector>
#include <array>
#include <stdexcept>
#include <string>
#include <algorithm>
#include <limits>
#include <cstring>

#include "effects.generated.h"

static void check(VkResult r, const char* what) {
    if (r != VK_SUCCESS) throw std::runtime_error(std::string(what)+" (Vulkan "+std::to_string(r)+")");
}
struct Frame {
    VkCommandPool pool = VK_NULL_HANDLE;
    VkCommandBuffer command = VK_NULL_HANDLE;
    VkSemaphore acquired = VK_NULL_HANDLE;
    VkFence fence = VK_NULL_HANDLE;
    VkBuffer spectrumBuffer = VK_NULL_HANDLE;
    VkDeviceMemory spectrumMemory = VK_NULL_HANDLE;
    VkDescriptorSet backgroundSet = VK_NULL_HANDLE;
};
struct VulkanRenderer {
    ANativeWindow* window = nullptr;
    AAssetManager* assets = nullptr;
    VkInstance instance = VK_NULL_HANDLE;
    VkSurfaceKHR surface = VK_NULL_HANDLE;
    VkPhysicalDevice gpu = VK_NULL_HANDLE;
    VkDevice device = VK_NULL_HANDLE;
    VkQueue queue = VK_NULL_HANDLE;
    uint32_t queueFamily = 0;
    VkSwapchainKHR swapchain = VK_NULL_HANDLE;
    VkFormat format = VK_FORMAT_UNDEFINED;
    VkExtent2D extent{};
    VkExtent2D surfaceSize{};
    VkSurfaceTransformFlagBitsKHR surfaceTransform = VK_SURFACE_TRANSFORM_IDENTITY_BIT_KHR;
    float displayRotation = 0;
    bool surfaceSizeKnown = false;
    VkExtent2D swapLogical{};
    uint32_t surfacePollFrames = 0;
    VkRenderPass pass = VK_NULL_HANDLE;
    VkPipelineLayout layout = VK_NULL_HANDLE;
    VkBuffer backgroundBuffer = VK_NULL_HANDLE;
    VkDeviceMemory backgroundMemory = VK_NULL_HANDLE;
    VkDeviceSize backgroundSize = 0;
    VkDescriptorSetLayout backgroundLayout = VK_NULL_HANDLE;
    VkDescriptorPool backgroundPool = VK_NULL_HANDLE;
    std::array<VkPipeline,kFragmentAssets.size()> pipelines{};
    std::vector<VkImageView> views;
    std::vector<VkFramebuffer> buffers;
    // Present wait semaphores belong to swapchain images, so re-acquisition proves reuse safe.
    std::vector<VkSemaphore> presentReady;
    std::array<Frame,2> frames{};
    size_t frameIndex = 0;
    ~VulkanRenderer() { destroy(); }
    void init(ANativeWindow* w, AAssetManager* a) {
        window=w; assets=a;
        const char* extensions[]={VK_KHR_SURFACE_EXTENSION_NAME,VK_KHR_ANDROID_SURFACE_EXTENSION_NAME};
        VkApplicationInfo app{VK_STRUCTURE_TYPE_APPLICATION_INFO}; app.pApplicationName="Luma"; app.apiVersion=VK_API_VERSION_1_0;
        VkInstanceCreateInfo ci{VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO}; ci.pApplicationInfo=&app; ci.enabledExtensionCount=2; ci.ppEnabledExtensionNames=extensions;
        check(vkCreateInstance(&ci,nullptr,&instance),"Create instance");
        VkAndroidSurfaceCreateInfoKHR sci{VK_STRUCTURE_TYPE_ANDROID_SURFACE_CREATE_INFO_KHR}; sci.window=window;
        check(vkCreateAndroidSurfaceKHR(instance,&sci,nullptr,&surface),"Create Android surface");
        uint32_t count=0; check(vkEnumeratePhysicalDevices(instance,&count,nullptr),"Enumerate GPUs");
        std::vector<VkPhysicalDevice> devices(count); check(vkEnumeratePhysicalDevices(instance,&count,devices.data()),"Enumerate GPUs");
        for(auto candidate:devices) {
            uint32_t n=0;vkGetPhysicalDeviceQueueFamilyProperties(candidate,&n,nullptr);
            std::vector<VkQueueFamilyProperties> props(n);vkGetPhysicalDeviceQueueFamilyProperties(candidate,&n,props.data());
            for(uint32_t i=0;i<n;i++) {
                VkBool32 supported=VK_FALSE;check(vkGetPhysicalDeviceSurfaceSupportKHR(candidate,i,surface,&supported),"Surface support");
                if((props[i].queueFlags&VK_QUEUE_GRAPHICS_BIT)&&supported) { gpu=candidate;queueFamily=i;break; }
            }
            if(gpu) break;
        }
        if(!gpu) throw std::runtime_error("No Vulkan graphics/present queue");
        float priority=1;
        VkDeviceQueueCreateInfo qci{VK_STRUCTURE_TYPE_DEVICE_QUEUE_CREATE_INFO};qci.queueFamilyIndex=queueFamily;qci.queueCount=1;qci.pQueuePriorities=&priority;
        const char* devext=VK_KHR_SWAPCHAIN_EXTENSION_NAME;
        VkDeviceCreateInfo dci{VK_STRUCTURE_TYPE_DEVICE_CREATE_INFO};dci.queueCreateInfoCount=1;dci.pQueueCreateInfos=&qci;dci.enabledExtensionCount=1;dci.ppEnabledExtensionNames=&devext;
        check(vkCreateDevice(gpu,&dci,nullptr,&device),"Create device");vkGetDeviceQueue(device,queueFamily,0,&queue);
        createBackground();
        // Resolution/time/intensity, audio, motion and background toggle: 64 bytes.
        VkPushConstantRange range{VK_SHADER_STAGE_FRAGMENT_BIT,0,64};
        VkPipelineLayoutCreateInfo lci{VK_STRUCTURE_TYPE_PIPELINE_LAYOUT_CREATE_INFO};lci.setLayoutCount=1;lci.pSetLayouts=&backgroundLayout;lci.pushConstantRangeCount=1;lci.pPushConstantRanges=&range;
        check(vkCreatePipelineLayout(device,&lci,nullptr,&layout),"Pipeline layout");
        for(auto& frame:frames) {
            VkCommandPoolCreateInfo pci{VK_STRUCTURE_TYPE_COMMAND_POOL_CREATE_INFO};pci.flags=VK_COMMAND_POOL_CREATE_RESET_COMMAND_BUFFER_BIT;pci.queueFamilyIndex=queueFamily;
            check(vkCreateCommandPool(device,&pci,nullptr,&frame.pool),"Command pool");
            VkCommandBufferAllocateInfo cai{VK_STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO};cai.commandPool=frame.pool;cai.level=VK_COMMAND_BUFFER_LEVEL_PRIMARY;cai.commandBufferCount=1;
            check(vkAllocateCommandBuffers(device,&cai,&frame.command),"Command buffer");
            VkSemaphoreCreateInfo sem{VK_STRUCTURE_TYPE_SEMAPHORE_CREATE_INFO};check(vkCreateSemaphore(device,&sem,nullptr,&frame.acquired),"Acquire semaphore");
            VkFenceCreateInfo fci{VK_STRUCTURE_TYPE_FENCE_CREATE_INFO};fci.flags=VK_FENCE_CREATE_SIGNALED_BIT;check(vkCreateFence(device,&fci,nullptr,&frame.fence),"Frame fence");
        }
        createSwapchain();
    }
    void createBackground() {
        VkPhysicalDeviceMemoryProperties properties;vkGetPhysicalDeviceMemoryProperties(gpu,&properties);
        VkMemoryRequirements requirements{};
        VkMemoryAllocateInfo allocation{VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO};
        const std::string name="bg.rgba";
        AAsset* asset=AAssetManager_open(assets,name.c_str(),AASSET_MODE_BUFFER);
        if(!asset)throw std::runtime_error("Missing background asset: "+name);
        const size_t size=AAsset_getLength(asset);
        std::vector<uint32_t> pixels((size+3)/4);
        auto read=AAsset_read(asset,pixels.data(),size);AAsset_close(asset);
        if(read!=static_cast<int>(size)||size<8||size!=8ull+uint64_t(pixels[0])*pixels[1]*4)throw std::runtime_error("Invalid background asset: "+name);
        backgroundSize=size;
        VkBufferCreateInfo buffer{VK_STRUCTURE_TYPE_BUFFER_CREATE_INFO};buffer.size=size;buffer.usage=VK_BUFFER_USAGE_STORAGE_BUFFER_BIT;
        check(vkCreateBuffer(device,&buffer,nullptr,&backgroundBuffer),"Background buffer");
        vkGetBufferMemoryRequirements(device,backgroundBuffer,&requirements);
        uint32_t type=UINT32_MAX;
        for(uint32_t i=0;i<properties.memoryTypeCount;++i)if((requirements.memoryTypeBits&(1u<<i))&&
            (properties.memoryTypes[i].propertyFlags&(VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT|VK_MEMORY_PROPERTY_HOST_COHERENT_BIT))==(VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT|VK_MEMORY_PROPERTY_HOST_COHERENT_BIT)){type=i;break;}
        if(type==UINT32_MAX)throw std::runtime_error("No background buffer memory");
        allocation.allocationSize=requirements.size;allocation.memoryTypeIndex=type;
        check(vkAllocateMemory(device,&allocation,nullptr,&backgroundMemory),"Background memory");
        check(vkBindBufferMemory(device,backgroundBuffer,backgroundMemory,0),"Bind background memory");
        void* mapped=nullptr;check(vkMapMemory(device,backgroundMemory,0,size,0,&mapped),"Map background memory");
        std::memcpy(mapped,pixels.data(),size);vkUnmapMemory(device,backgroundMemory);
        VkDescriptorSetLayoutBinding bindings[2]{};
        for(uint32_t i=0;i<2;++i){bindings[i].binding=i;bindings[i].descriptorType=VK_DESCRIPTOR_TYPE_STORAGE_BUFFER;bindings[i].descriptorCount=1;bindings[i].stageFlags=VK_SHADER_STAGE_FRAGMENT_BIT;}
        VkDescriptorSetLayoutCreateInfo layoutInfo{VK_STRUCTURE_TYPE_DESCRIPTOR_SET_LAYOUT_CREATE_INFO};layoutInfo.bindingCount=2;layoutInfo.pBindings=bindings;
        check(vkCreateDescriptorSetLayout(device,&layoutInfo,nullptr,&backgroundLayout),"Background descriptor layout");
        VkDescriptorPoolSize poolSize{VK_DESCRIPTOR_TYPE_STORAGE_BUFFER,4};
        VkDescriptorPoolCreateInfo pool{VK_STRUCTURE_TYPE_DESCRIPTOR_POOL_CREATE_INFO};pool.maxSets=2;pool.poolSizeCount=1;pool.pPoolSizes=&poolSize;
        check(vkCreateDescriptorPool(device,&pool,nullptr,&backgroundPool),"Background descriptor pool");
        for(auto& frame:frames) {
            VkBufferCreateInfo spectrumInfo{VK_STRUCTURE_TYPE_BUFFER_CREATE_INFO};spectrumInfo.size=1152;spectrumInfo.usage=VK_BUFFER_USAGE_STORAGE_BUFFER_BIT;
            check(vkCreateBuffer(device,&spectrumInfo,nullptr,&frame.spectrumBuffer),"Spectrum buffer");
            vkGetBufferMemoryRequirements(device,frame.spectrumBuffer,&requirements);
            uint32_t type=UINT32_MAX;
            for(uint32_t i=0;i<properties.memoryTypeCount;++i)if((requirements.memoryTypeBits&(1u<<i))&&
                (properties.memoryTypes[i].propertyFlags&(VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT|VK_MEMORY_PROPERTY_HOST_COHERENT_BIT))==(VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT|VK_MEMORY_PROPERTY_HOST_COHERENT_BIT)){type=i;break;}
            if(type==UINT32_MAX)throw std::runtime_error("No spectrum buffer memory");
            allocation.allocationSize=requirements.size;allocation.memoryTypeIndex=type;
            check(vkAllocateMemory(device,&allocation,nullptr,&frame.spectrumMemory),"Spectrum memory");
            check(vkBindBufferMemory(device,frame.spectrumBuffer,frame.spectrumMemory,0),"Bind spectrum memory");
            VkDescriptorSetAllocateInfo set{VK_STRUCTURE_TYPE_DESCRIPTOR_SET_ALLOCATE_INFO};set.descriptorPool=backgroundPool;set.descriptorSetCount=1;set.pSetLayouts=&backgroundLayout;
            check(vkAllocateDescriptorSets(device,&set,&frame.backgroundSet),"Background descriptor set");
            VkDescriptorBufferInfo infos[2]={{backgroundBuffer,0,backgroundSize},{frame.spectrumBuffer,0,1152}};
            VkWriteDescriptorSet writes[2]{};
            for(uint32_t i=0;i<2;++i){writes[i].sType=VK_STRUCTURE_TYPE_WRITE_DESCRIPTOR_SET;writes[i].dstSet=frame.backgroundSet;writes[i].dstBinding=i;writes[i].descriptorCount=1;writes[i].descriptorType=VK_DESCRIPTOR_TYPE_STORAGE_BUFFER;writes[i].pBufferInfo=&infos[i];}
            vkUpdateDescriptorSets(device,2,writes,0,nullptr);
        }
    }
    VkShaderModule shader(const char* file) {
        AAsset* asset=AAssetManager_open(assets,file,AASSET_MODE_BUFFER);
        if(!asset) throw std::runtime_error(std::string("Missing shader: ")+file);
        size_t size=AAsset_getLength(asset);
        std::vector<uint32_t> bytes((size+3)/4);
        auto read=AAsset_read(asset,bytes.data(),size);AAsset_close(asset);
        if(read!=static_cast<int>(size)) throw std::runtime_error("Read shader failed");
        VkShaderModuleCreateInfo ci{VK_STRUCTURE_TYPE_SHADER_MODULE_CREATE_INFO};ci.codeSize=size;ci.pCode=bytes.data();
        VkShaderModule result;check(vkCreateShaderModule(device,&ci,nullptr,&result),"Shader module");return result;
    }
    void createSwapchain() {
        VkSurfaceCapabilitiesKHR cap{};check(vkGetPhysicalDeviceSurfaceCapabilitiesKHR(gpu,surface,&cap),"Surface capabilities");
        uint32_t n=0;check(vkGetPhysicalDeviceSurfaceFormatsKHR(gpu,surface,&n,nullptr),"Surface formats");
        if(!n) throw std::runtime_error("No surface format");
        std::vector<VkSurfaceFormatKHR> formats(n);check(vkGetPhysicalDeviceSurfaceFormatsKHR(gpu,surface,&n,formats.data()),"Surface formats");
        auto chosen=formats[0];
        for(auto f:formats) if(f.format==VK_FORMAT_R8G8B8A8_UNORM||f.format==VK_FORMAT_B8G8R8A8_UNORM) { chosen=f;break; }
        if(chosen.format==VK_FORMAT_UNDEFINED) chosen.format=VK_FORMAT_R8G8B8A8_UNORM;
        format=chosen.format;
        // SurfaceHolder's size is authoritative: Vulkan's extent and transform hint lag a rotation,
        // and a buffer whose aspect differs from the view is stretched to fill it.
        VkExtent2D logical=surfaceSize;
        if(!surfaceSizeKnown){logical.width=static_cast<uint32_t>(ANativeWindow_getWidth(window));logical.height=static_cast<uint32_t>(ANativeWindow_getHeight(window));}
        if(!logical.width||!logical.height)return;
        // Identity buffers keep the view's orientation and the compositor rotates them, so no hint can mismatch.
        if(cap.supportedTransforms&VK_SURFACE_TRANSFORM_IDENTITY_BIT_KHR)cap.currentTransform=VK_SURFACE_TRANSFORM_IDENTITY_BIT_KHR;
        const bool quarterTurn=cap.currentTransform==VK_SURFACE_TRANSFORM_ROTATE_90_BIT_KHR||
            cap.currentTransform==VK_SURFACE_TRANSFORM_ROTATE_270_BIT_KHR;
        extent=quarterTurn?VkExtent2D{logical.height,logical.width}:logical;
        const float fit=std::min({1.0f,float(cap.maxImageExtent.width)/extent.width,float(cap.maxImageExtent.height)/extent.height});
        extent={std::max(1u,uint32_t(extent.width*fit)),std::max(1u,uint32_t(extent.height*fit))};
        uint32_t imageCount=std::max(2u,cap.minImageCount);if(cap.maxImageCount)imageCount=std::min(imageCount,cap.maxImageCount);
        VkCompositeAlphaFlagBitsKHR alpha=VK_COMPOSITE_ALPHA_OPAQUE_BIT_KHR;
        for(auto option:{VK_COMPOSITE_ALPHA_OPAQUE_BIT_KHR,VK_COMPOSITE_ALPHA_INHERIT_BIT_KHR,VK_COMPOSITE_ALPHA_PRE_MULTIPLIED_BIT_KHR,VK_COMPOSITE_ALPHA_POST_MULTIPLIED_BIT_KHR}) if(cap.supportedCompositeAlpha&option){alpha=option;break;}
        VkSwapchainCreateInfoKHR ci{VK_STRUCTURE_TYPE_SWAPCHAIN_CREATE_INFO_KHR};ci.surface=surface;ci.minImageCount=imageCount;ci.imageFormat=format;ci.imageColorSpace=chosen.colorSpace;ci.imageExtent=extent;ci.imageArrayLayers=1;ci.imageUsage=VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT;ci.imageSharingMode=VK_SHARING_MODE_EXCLUSIVE;ci.preTransform=cap.currentTransform;ci.compositeAlpha=alpha;ci.presentMode=VK_PRESENT_MODE_FIFO_KHR;ci.clipped=VK_TRUE;
        check(vkCreateSwapchainKHR(device,&ci,nullptr,&swapchain),"Swapchain");
        swapLogical=logical;
        surfaceTransform=cap.currentTransform;
        displayRotation=surfaceTransform==VK_SURFACE_TRANSFORM_ROTATE_90_BIT_KHR?1.0f:
            surfaceTransform==VK_SURFACE_TRANSFORM_ROTATE_180_BIT_KHR?2.0f:
            surfaceTransform==VK_SURFACE_TRANSFORM_ROTATE_270_BIT_KHR?3.0f:0.0f;
        surfacePollFrames=0;
        VkAttachmentDescription attachment{};attachment.format=format;attachment.samples=VK_SAMPLE_COUNT_1_BIT;attachment.loadOp=VK_ATTACHMENT_LOAD_OP_DONT_CARE;attachment.storeOp=VK_ATTACHMENT_STORE_OP_STORE;attachment.stencilLoadOp=VK_ATTACHMENT_LOAD_OP_DONT_CARE;attachment.stencilStoreOp=VK_ATTACHMENT_STORE_OP_DONT_CARE;attachment.initialLayout=VK_IMAGE_LAYOUT_UNDEFINED;attachment.finalLayout=VK_IMAGE_LAYOUT_PRESENT_SRC_KHR;
        VkAttachmentReference color{0,VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL};
        VkSubpassDescription sub{};sub.pipelineBindPoint=VK_PIPELINE_BIND_POINT_GRAPHICS;sub.colorAttachmentCount=1;sub.pColorAttachments=&color;
        VkSubpassDependency dep{};dep.srcSubpass=VK_SUBPASS_EXTERNAL;dep.dstSubpass=0;dep.srcStageMask=VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT;dep.dstStageMask=VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT;dep.dstAccessMask=VK_ACCESS_COLOR_ATTACHMENT_WRITE_BIT;
        VkRenderPassCreateInfo rp{VK_STRUCTURE_TYPE_RENDER_PASS_CREATE_INFO};rp.attachmentCount=1;rp.pAttachments=&attachment;rp.subpassCount=1;rp.pSubpasses=&sub;rp.dependencyCount=1;rp.pDependencies=&dep;check(vkCreateRenderPass(device,&rp,nullptr,&pass),"Render pass");
        createPipeline(0);
        check(vkGetSwapchainImagesKHR(device,swapchain,&n,nullptr),"Swapchain images");std::vector<VkImage> images(n);check(vkGetSwapchainImagesKHR(device,swapchain,&n,images.data()),"Swapchain images");
        for(auto image:images) {
            VkImageViewCreateInfo iv{VK_STRUCTURE_TYPE_IMAGE_VIEW_CREATE_INFO};iv.image=image;iv.viewType=VK_IMAGE_VIEW_TYPE_2D;iv.format=format;iv.subresourceRange.aspectMask=VK_IMAGE_ASPECT_COLOR_BIT;iv.subresourceRange.levelCount=1;iv.subresourceRange.layerCount=1;
            VkImageView view;check(vkCreateImageView(device,&iv,nullptr,&view),"Image view");views.push_back(view);
            VkFramebufferCreateInfo fb{VK_STRUCTURE_TYPE_FRAMEBUFFER_CREATE_INFO};fb.renderPass=pass;fb.attachmentCount=1;fb.pAttachments=&views.back();fb.width=extent.width;fb.height=extent.height;fb.layers=1;
            VkFramebuffer buffer;check(vkCreateFramebuffer(device,&fb,nullptr,&buffer),"Framebuffer");buffers.push_back(buffer);
            VkSemaphoreCreateInfo sem{VK_STRUCTURE_TYPE_SEMAPHORE_CREATE_INFO};VkSemaphore s;check(vkCreateSemaphore(device,&sem,nullptr,&s),"Present semaphore");presentReady.push_back(s);
        }
    }
    void createPipeline(size_t index) {
        if(index>=pipelines.size()) throw std::runtime_error("Unknown effect index");
        if(pipelines[index]) return;
        auto vs=shader("shaders/fullscreen.vert.spv");
        VkShaderModule fs=VK_NULL_HANDLE;
        try { fs=shader(kFragmentAssets[index]); }
        catch(...) { vkDestroyShaderModule(device,vs,nullptr); throw; }
        VkPipelineShaderStageCreateInfo stages[2]{};
        stages[0].sType=stages[1].sType=VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO;stages[0].stage=VK_SHADER_STAGE_VERTEX_BIT;stages[0].module=vs;stages[0].pName="main";stages[1].stage=VK_SHADER_STAGE_FRAGMENT_BIT;stages[1].module=fs;stages[1].pName="main";
        VkPipelineVertexInputStateCreateInfo vi{VK_STRUCTURE_TYPE_PIPELINE_VERTEX_INPUT_STATE_CREATE_INFO};
        VkPipelineInputAssemblyStateCreateInfo ia{VK_STRUCTURE_TYPE_PIPELINE_INPUT_ASSEMBLY_STATE_CREATE_INFO};ia.topology=VK_PRIMITIVE_TOPOLOGY_TRIANGLE_LIST;
        VkPipelineViewportStateCreateInfo vp{VK_STRUCTURE_TYPE_PIPELINE_VIEWPORT_STATE_CREATE_INFO};vp.viewportCount=vp.scissorCount=1;
        VkPipelineRasterizationStateCreateInfo rs{VK_STRUCTURE_TYPE_PIPELINE_RASTERIZATION_STATE_CREATE_INFO};rs.polygonMode=VK_POLYGON_MODE_FILL;rs.cullMode=VK_CULL_MODE_NONE;rs.frontFace=VK_FRONT_FACE_COUNTER_CLOCKWISE;rs.lineWidth=1;
        VkPipelineMultisampleStateCreateInfo ms{VK_STRUCTURE_TYPE_PIPELINE_MULTISAMPLE_STATE_CREATE_INFO};ms.rasterizationSamples=VK_SAMPLE_COUNT_1_BIT;
        VkPipelineColorBlendAttachmentState blend{};blend.colorWriteMask=15;
        VkPipelineColorBlendStateCreateInfo cb{VK_STRUCTURE_TYPE_PIPELINE_COLOR_BLEND_STATE_CREATE_INFO};cb.attachmentCount=1;cb.pAttachments=&blend;
        VkDynamicState dynamics[]={VK_DYNAMIC_STATE_VIEWPORT,VK_DYNAMIC_STATE_SCISSOR};
        VkPipelineDynamicStateCreateInfo ds{VK_STRUCTURE_TYPE_PIPELINE_DYNAMIC_STATE_CREATE_INFO};ds.dynamicStateCount=2;ds.pDynamicStates=dynamics;
        VkGraphicsPipelineCreateInfo pc{VK_STRUCTURE_TYPE_GRAPHICS_PIPELINE_CREATE_INFO};pc.stageCount=2;pc.pStages=stages;pc.pVertexInputState=&vi;pc.pInputAssemblyState=&ia;pc.pViewportState=&vp;pc.pRasterizationState=&rs;pc.pMultisampleState=&ms;pc.pColorBlendState=&cb;pc.pDynamicState=&ds;pc.layout=layout;pc.renderPass=pass;
        auto result=vkCreateGraphicsPipelines(device,VK_NULL_HANDLE,1,&pc,nullptr,&pipelines[index]);vkDestroyShaderModule(device,vs,nullptr);vkDestroyShaderModule(device,fs,nullptr);check(result,"Graphics pipeline");
    }
    void clearSwapchain() {
        if(!device)return;
        for(auto b:buffers)vkDestroyFramebuffer(device,b,nullptr);buffers.clear();
        for(auto v:views)vkDestroyImageView(device,v,nullptr);views.clear();
        for(auto s:presentReady)vkDestroySemaphore(device,s,nullptr);presentReady.clear();
        for(auto& pipeline:pipelines) { if(pipeline) vkDestroyPipeline(device,pipeline,nullptr); pipeline=VK_NULL_HANDLE; }
        if(pass)vkDestroyRenderPass(device,pass,nullptr);pass=VK_NULL_HANDLE;
        if(swapchain)vkDestroySwapchainKHR(device,swapchain,nullptr);swapchain=VK_NULL_HANDLE;
    }
    void resize() {check(vkDeviceWaitIdle(device),"Resize wait");clearSwapchain();createSwapchain();}
    void setSurfaceSize(uint32_t width,uint32_t height) {surfaceSize={width,height};surfaceSizeKnown=true;resize();}
    void refreshSurface() {
        VkSurfaceCapabilitiesKHR cap{};check(vkGetPhysicalDeviceSurfaceCapabilitiesKHR(gpu,surface,&cap),"Surface capabilities");
        VkExtent2D logical=surfaceSize;
        if(!surfaceSizeKnown){logical.width=static_cast<uint32_t>(ANativeWindow_getWidth(window));logical.height=static_cast<uint32_t>(ANativeWindow_getHeight(window));}
        // With identity buffers a rotation hint alone (and the SUBOPTIMAL it causes) needs no rebuild.
        const bool transformChanged=!(cap.supportedTransforms&VK_SURFACE_TRANSFORM_IDENTITY_BIT_KHR)&&cap.currentTransform!=surfaceTransform;
        if(transformChanged||logical.width!=swapLogical.width||logical.height!=swapLogical.height)resize();
    }
    bool draw(float time,float intensity,size_t effectIndex,const float* audio,const float* motion,bool backgroundEnabled,const float* spectrum) {
        if(!swapchain){createSwapchain();if(!swapchain)return true;}
        if(++surfacePollFrames>=15){surfacePollFrames=0;refreshSurface();if(!swapchain)return true;}
        createPipeline(effectIndex);
        auto& frame=frames[frameIndex];
        check(vkWaitForFences(device,1,&frame.fence,VK_TRUE,UINT64_MAX),"Wait frame");
        void* spectrumData=nullptr;check(vkMapMemory(device,frame.spectrumMemory,0,1152,0,&spectrumData),"Map spectrum buffer");
        std::memcpy(spectrumData,spectrum,1152);vkUnmapMemory(device,frame.spectrumMemory);
        uint32_t image;
        auto acquired=vkAcquireNextImageKHR(device,swapchain,UINT64_MAX,frame.acquired,VK_NULL_HANDLE,&image);
        if(acquired==VK_ERROR_OUT_OF_DATE_KHR){resize();return true;}
        if(acquired!=VK_SUCCESS&&acquired!=VK_SUBOPTIMAL_KHR)check(acquired,"Acquire image");
        check(vkResetCommandPool(device,frame.pool,0),"Reset pool");
        VkCommandBufferBeginInfo begin{VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO};begin.flags=VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT;check(vkBeginCommandBuffer(frame.command,&begin),"Begin frame");
        VkRenderPassBeginInfo rp{VK_STRUCTURE_TYPE_RENDER_PASS_BEGIN_INFO};rp.renderPass=pass;rp.framebuffer=buffers[image];rp.renderArea.extent=extent;
        vkCmdBeginRenderPass(frame.command,&rp,VK_SUBPASS_CONTENTS_INLINE);vkCmdBindPipeline(frame.command,VK_PIPELINE_BIND_POINT_GRAPHICS,pipelines[effectIndex]);
        VkViewport viewport{0,0,float(extent.width),float(extent.height),0,1};VkRect2D scissor{{0,0},extent};vkCmdSetViewport(frame.command,0,1,&viewport);vkCmdSetScissor(frame.command,0,1,&scissor);
        vkCmdBindDescriptorSets(frame.command,VK_PIPELINE_BIND_POINT_GRAPHICS,layout,0,1,&frame.backgroundSet,0,nullptr);
        float params[16]={float(extent.width),float(extent.height),time,intensity,
            audio[0],audio[1],audio[2],audio[3],motion[0],motion[1],motion[2],motion[3],backgroundEnabled?1.0f:0.0f,displayRotation,0,0};
        vkCmdPushConstants(frame.command,layout,VK_SHADER_STAGE_FRAGMENT_BIT,0,sizeof(params),params);vkCmdDraw(frame.command,3,1,0,0);vkCmdEndRenderPass(frame.command);check(vkEndCommandBuffer(frame.command),"End frame");
        VkPipelineStageFlags wait=VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT;
        VkSubmitInfo submit{VK_STRUCTURE_TYPE_SUBMIT_INFO};submit.waitSemaphoreCount=1;submit.pWaitSemaphores=&frame.acquired;submit.pWaitDstStageMask=&wait;submit.commandBufferCount=1;submit.pCommandBuffers=&frame.command;submit.signalSemaphoreCount=1;submit.pSignalSemaphores=&presentReady[image];
        check(vkResetFences(device,1,&frame.fence),"Reset fence");check(vkQueueSubmit(queue,1,&submit,frame.fence),"Submit frame");
        VkPresentInfoKHR present{VK_STRUCTURE_TYPE_PRESENT_INFO_KHR};present.waitSemaphoreCount=1;present.pWaitSemaphores=&presentReady[image];present.swapchainCount=1;present.pSwapchains=&swapchain;present.pImageIndices=&image;
        auto result=vkQueuePresentKHR(queue,&present);frameIndex=(frameIndex+1)%frames.size();
        if(result==VK_ERROR_OUT_OF_DATE_KHR)resize();
        else if(result==VK_SUBOPTIMAL_KHR||acquired==VK_SUBOPTIMAL_KHR)refreshSurface();
        else check(result,"Present frame");
        return true;
    }
    void destroy() {
        if(device) {
            vkDeviceWaitIdle(device);clearSwapchain();
            for(auto& f:frames){if(f.pool)vkDestroyCommandPool(device,f.pool,nullptr);if(f.acquired)vkDestroySemaphore(device,f.acquired,nullptr);if(f.fence)vkDestroyFence(device,f.fence,nullptr);}
            if(layout)vkDestroyPipelineLayout(device,layout,nullptr);
            for(auto& f:frames){if(f.spectrumBuffer)vkDestroyBuffer(device,f.spectrumBuffer,nullptr);if(f.spectrumMemory)vkFreeMemory(device,f.spectrumMemory,nullptr);}
            if(backgroundPool)vkDestroyDescriptorPool(device,backgroundPool,nullptr);
            if(backgroundLayout)vkDestroyDescriptorSetLayout(device,backgroundLayout,nullptr);
            if(backgroundBuffer)vkDestroyBuffer(device,backgroundBuffer,nullptr);
            if(backgroundMemory)vkFreeMemory(device,backgroundMemory,nullptr);
            vkDestroyDevice(device,nullptr);device=VK_NULL_HANDLE;
        }
        if(surface)vkDestroySurfaceKHR(instance,surface,nullptr);
        if(instance)vkDestroyInstance(instance,nullptr);
        if(window)ANativeWindow_release(window);window=nullptr;
    }
};
